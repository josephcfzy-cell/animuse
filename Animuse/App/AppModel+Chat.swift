import SwiftUI
import UniformTypeIdentifiers

/// One line of the conversation shown under the canvas.
struct ChatMessage: Identifiable, Hashable, Codable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    let role: Role
    var text: String
}

/// Exact, reversible editor operations are not delegated to a model.
enum ImmediateEditorCommand: Equatable {
    case clearCanvas, clearBackground, clearAnimation, undo, redo, play, pause

    static func normalized(_ raw: String) -> String {
        raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "。！？!?，, ."))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parse(_ raw: String, previous: [ChatMessage] = []) -> Self? {
        let text = normalized(raw)
        let allClearReplies: Set<String> = ["全部清空", "全部清空啊", "全清空", "都清空", "全部删除", "都删除", "都删掉", "全删", "全部删掉", "全都删除"]
        switch text {
        case "清空画板", "清除画板", "清空整个画板", "清空画板啊", "把画板清空", "清空画板所有内容", "清空画板上的所有内容", "清空舞台", "清空整个舞台", "清空画布", "清除画布", "清空整个画布", "清空画布啊", "把画布清空", "清空画布所有内容", "清空画布上的所有内容",
             "删除画布上所有角色、图层、骨骼和粒子，保留当前工程，直接执行",
             "删除所有角色和图层", "clear canvas": return .clearCanvas
        case "清空背景", "清除背景", "背景透明", "clear background": return .clearBackground
        case "清空动画", "清空关键帧", "清空时间轴关键帧", "clear animation": return .clearAnimation
        case "撤销", "撤销上一步", "undo": return .undo
        case "重做", "恢复上一步", "redo": return .redo
        case "播放", "开始播放", "继续播放", "play": return .play
        case "暂停", "暂停播放", "停止播放", "pause": return .pause
        default: break
        }
        // Only interpret legacy clarification choices in the current task,
        // immediately after a canvas-clear discussion. Never infer file deletion.
        guard previous.count >= 2, let answer = previous.last, answer.role == .assistant,
              let request = previous.dropLast().last, request.role == .user else { return nil }
        let recent = previous.suffix(6)
        guard recent.contains(where: { $0.role == .user && parse($0.text) == .clearCanvas }),
              (answer.text.contains("清空") || answer.text.contains("删除")),
              !answer.text.contains("永久删除"), !answer.text.contains("工程文件") else { return nil }
        if allClearReplies.contains(text),
           parse(request.text) == .clearCanvas || allClearReplies.contains(normalized(request.text)) {
            return .clearCanvas
        }
        let number = text == "第二个" || text == "选2" || text == "选第二个" ? "2" :
            (text == "第一个" || text == "选1" || text == "选第一个" ? "1" : text)
        guard ["1", "2", "3"].contains(number) else { return nil }
        let pieces = answer.text.components(separatedBy: CharacterSet(charactersIn: "；;\n"))
        guard let option = pieces.first(where: {
            let s = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return s.hasPrefix(number + ")") || s.hasPrefix(number + "）") || s.hasPrefix(number + "、") ||
                s.contains("：" + number + ")") || s.contains("：" + number + "）") ||
                s.contains("：" + " " + number + ")")
        }) else { return nil }
        if option.contains("工程文件") || option.contains("永久删除") { return nil }
        if (option.contains("全部角色") || option.contains("所有角色")) && option.contains("图层") { return .clearCanvas }
        if option.contains("背景") && (option.contains("透明") || option.contains("保留")) { return .clearBackground }
        if option.contains("关键帧") && option.contains("保留") { return .clearAnimation }
        return nil
    }
}

// MARK: - Chat-first operation: the user describes, the app does.

extension AppModel {
    /// A local choice never implies permission to send the prompt to a remote endpoint.
    var effectivePlannerKind: PlannerKind {
        switch plannerKind {
        case .onDevice: return OnDevicePlannerSupport.available ? .onDevice : .builtin
        case .cloud: return cloudAPIKey.isEmpty ? .builtin : .cloud
        case .builtin: return .builtin
        }
    }

    func chatPlanner(_ kind: PlannerKind) -> any Planner {
        switch kind {
        case .onDevice: return makeOnDevicePlanner() ?? BuiltInPlannerService()
        case .cloud:
            #if ANIMUSE_CONTROLLER_HOST
            if let taskTestPlanner { return taskTestPlanner }
            #endif
            return CloudPlanner(baseURL: cloudBaseURL, apiKey: cloudAPIKey,
                                model: resolvedCloudModel, provider: cloudProvider,
                                generation: cloudGeneration(for:resolvedCloudModel),
                                diagnostic: { DiagLog.note("云端·请求", $0) })
        case .builtin: return BuiltInPlannerService()
        }
    }

    /// Captured on the main actor. Never persist or log this comparison.
    private func settingsCheck() -> () -> Bool {
        let selection = plannerKind, provider = cloudProvider, address = cloudBaseURL
        let model = cloudModel, key = cloudAPIKey
        let scope = chatCloudScope, configuration = filmConfigurationID
        return { [weak self] in
            guard let self else { return false }
            return self.chatCloudScope == scope && self.filmConfigurationID == configuration &&
                self.plannerKind == selection && self.cloudProvider == provider &&
                self.cloudBaseURL == address && self.cloudModel == model && self.cloudAPIKey == key
        }
    }

    private func planningError(_ error: Error) -> String {
        if let generation = error as? CloudWire.GenerationError { return generation.localizedDescription }
        if let failure = error as? PlannerError {
            switch failure {
            case .notConfigured: return "请检查云端地址、密钥和模型名称。"
            case .unavailable: return "这台设备暂时无法使用端侧模型。"
            case .badStatus(let status):
                switch status {
                case "401", "403": return "云端认证失败，请核对密钥和访问权限。"
                case "429": return "云端请求受限，请稍后再试。"
                case "400", "422": return "云端拒绝请求（HTTP \(status)），请核对模型是否支持当前协议及工具调用。"
                case "404": return "云端接口或模型未找到（HTTP 404），请检查地址和模型名称。"
                default: return "云端请求失败（HTTP \(status)）。"
                }
            case .parse, .empty: return "没有收到可用的动画计划。"
            }
        }
        if let network = error as? URLError {
            switch network.code {
            case .timedOut: return "等待云端响应超时。"
            case .notConnectedToInternet, .networkConnectionLost: return "网络连接不可用或已中断。"
            case .cannotFindHost, .dnsLookupFailed: return "无法解析云端接口域名，请核对地址。"
            case .cannotConnectToHost: return "无法连接云端服务，请检查地址及网络。"
            case .secureConnectionFailed, .serverCertificateUntrusted: return "云端 HTTPS 连接或证书验证失败。"
            default: return "模型网络请求失败（\(network.code.rawValue)）。"
            }
        }
        return "模型请求未完成。未收到可执行结果。"
    }

    /// Only an exact user command may open a local clipboard preview. Ignore
    /// a substring match *only* when the film parser placed it in speech.
    /// Never turn a stripped story or a planner reply into permission.
    private static func frameCopyIntent(_ prompt: String) -> Bool? {
        let goal = DirectorRequest.explicitAgentGoal(prompt) ?? prompt
        let match = StudioFrameCopyRequest.match
        guard let exact = match(DirectorRequest.withoutLocalPrefix(goal)) else { return nil }
        if exact { return true }
        guard goal.utf8.count <= 4800,
              let voice = try? FilmAgentStory.VoicePlan.parse(goal),
              match(voice.story) == nil,
              match(voice.line ?? "") != nil || voice.cues.contains(where:{ match($0.text) != nil }),
              DirectorRequest.routes(prompt) else { return false }
        return nil
    }

    /// Only an explicit Agent-prefixed reseed requests this one model call.
    /// Bind the two user taps locally: the model sees the intent and frame
    /// addresses, never the project, prompt, pictures, names or coordinates.
    private func proposeTrackingReseed(_ action:ActionSpec, model:String) async throws {
        guard let selection = StudioProduction.trackingSelection(action), let reset = selection.reseed,
              let mode = MotionTracking.Mode(rawValue:action.shape) else { throw StudioToolSession.Problem.invalid }
        let intent:String
        switch mode {
        case .follow: intent = "Keep the overlay's initial offset while following the landmark."
        case .pin: intent = "Attach the overlay pivot directly to the landmark."
        case .stabilize: intent = "Apply the inverse translation to the reference itself."
        }
        let task = "\(intent) Start at frame \(selection.window.first), switch to the replacement landmark sample at frame \(reset.frame), end at frame \(selection.window.last)."
        let schema = AnimationAgent.schema("track_motion",
            "Plan a strict single-marker translation with two user-bound local samples. Frame numbers are inclusive.",
            ["mode":["type":"string","enum":["follow","pin","stabilize"]] as [String:Any],
             "first_frame":["type":"integer"], "reseed_frame":["type":"integer"], "last_frame":["type":"integer"]])
        #if ANIMUSE_CONTROLLER_HOST
        guard let transport = animationAgentTestTransport else { throw StudioToolSession.Problem.invalid }
        #else
        let transport:AnyClass? = nil
        #endif
        let wire = try await cloudToolWire(model:model,protocolClass:transport)
        let request = try wire.toolRequest(task,system:"Choose follow to preserve offset, pin to attach a pivot, stabilize for inverse motion. Use track_motion once with exact project frames. No prose.",
                                           schemas:[schema],history:[],maxBytes:32768)
        try Task.checkCancellation()
        let data = try await StudioDispatch.send(request,protocolClass:transport,resourceTimeout:30)
        let call = try wire.decode(data)
        let expected:[String:Any] = ["mode":action.shape,"first_frame":selection.window.first,
                                     "reseed_frame":reset.frame,"last_frame":selection.window.last]
        let canonical = try JSONSerialization.data(withJSONObject:expected,options:.sortedKeys)
        guard call.name == "track_motion", canonical == Data(call.wireArguments.utf8)
        else { throw StudioToolSession.Problem.inconsistent }
    }

    func sendChat(_ raw: String, standaloneReviewConfiguration: UUID? = nil, inkPreviewConfiguration:UUID?=nil, studyStyle:String?=nil,autoPortrait:Bool=false,pairedPortrait:Bool=false,wardrobePortrait:Bool=false) async {
        DiagLog.note("提交", "控制器收到文字指令 · \(raw.count) 字")
        await generateAnimation(raw, inChat: true, standaloneReviewConfiguration:standaloneReviewConfiguration,inkPreviewConfiguration:inkPreviewConfiguration,studyStyle:studyStyle,autoPortrait:autoPortrait,pairedPortrait:pairedPortrait,wardrobePortrait:wardrobePortrait)
    }

    /// The conversation and optional tool drawer share a transaction and cannot interleave.
    func generateAnimation(_ raw: String, inChat: Bool, standaloneReviewConfiguration: UUID? = nil, inkPreviewConfiguration:UUID?=nil, studyStyle:String?=nil,autoPortrait:Bool=false,pairedPortrait:Bool=false,wardrobePortrait:Bool=false) async {
        guard !chatBusy, !isPlanning, pendingStudioReview == nil,
              pendingStudioHandoff == nil, !Task.isCancelled else {
            if inChat { DiagLog.note("提交", "控制器拒绝：忙碌、待确认或已取消") }
            return
        }
        let input = StudioReview.request(raw)
        if let ticket=inkPreviewConfiguration {
            guard inChat,input.preview,standaloneReviewConfiguration==nil,
                  ticket==filmConfigurationID,effectivePlannerKind == .cloud,
                  ChatStoryAction.inkPreview(raw)==raw else {
                showToast("画稿预演授权或模型已变化，未发送。",error:true)
                return
            }
        }
        let localOnly = DirectorRequest.requestsLocalOnly(input.prompt)
        let prompt = localOnly ? DirectorRequest.withoutLocalPrefix(input.prompt) : input.prompt
        let qcFollowUp = StudioPictureQC.followUp(prompt)
        // Explicit local batches under the Agent prefix still use the
        // existing request-bound parser, review and one-step undo. Even
        // malformed JSON must stay out of provider requests and task facts.
        let literal = DirectorRequest.explicitAgentGoal(prompt).flatMap { goal -> String? in
            guard goal.hasPrefix("工具调用") || goal.hasPrefix("制作流程") ||
                    (localOnly && StudioWorkspace.rigEditCommands.contains(where:goal.hasPrefix)) else { return nil }
            return goal
        }
        let text = literal ?? qcFollowUp ?? prompt
        if inChat { DiagLog.note("提交", "指令预解析完成") }
        guard !text.isEmpty, !chatBusy, !isPlanning, pendingStudioReview == nil, pendingStudioHandoff == nil, !Task.isCancelled else { return }
        let immediate = ImmediateEditorCommand.parse(text, previous: inChat ? chatMessages : [])
        // The synchronous clear checks portableMediaBusy, which includes both
        // flags below. An existing operation was already refused at entry.
        let clearingNow = immediate == .clearCanvas && !input.preview
        let epoch = documentEpoch, version = revision, playhead = currentTime, taskID = activeChatSessionID
        var answered = false
        if inChat {
            keyboardDismissRequest += 1
            chatDraft = ""
            chatMessages.append(ChatMessage(role: .user, text: raw))
            if chatMessages.count > 60 { chatMessages.removeFirst(chatMessages.count - 60) }
            chatBusy = !clearingNow
            showReplyCard = false
        } else {
            isPlanning = !clearingNow
            savePlannerSettings()
        }
        defer {
            if inChat {
                chatBusy = false
                if !answered && documentEpoch == epoch && activeChatSessionID == taskID && chatDraft.isEmpty { chatDraft = raw }
            } else {
                isPlanning = false
            }
            resolvedCloudModel = ""
        }

        #if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
        // Standalone artwork is a typed chat route, not an action inferred from a model reply.
        let artGoal = DirectorRequest.explicitAgentGoal(prompt) ?? prompt
        let artConsent = DirectorVisualConsent.split(artGoal)
        if wardrobePortrait && !pairedPortrait {answered=true;assistantNote("全身材质必须使用专属人物入口。");return}
        if pairedPortrait && !autoPortrait {answered=true;assistantNote("双焦画面对照只能从专用入口确认。");return}
        if autoPortrait,!ArtStudio.canAutoPortrait(ArtStudio.Command.parse(artConsent.story)) {
            answered=true;assistantNote("人物对照授权不能用在其他任务。");return
        }
        if let cmd=FreeSVGStudio.Command.parse(artConsent.story) {
            answered=true
            guard inChat,!input.preview,cmd == .export || !localOnly else {assistantNote("自由 SVG 原画请在文字对话内使用；没有生成或发送。");return}
            guard !artConsent.enabled || standaloneReviewConfiguration==filmConfigurationID else {assistantNote("请用原画菜单重新授权本次 SVG 审片。");return}
            guard studyStyle==nil || (artConsent.enabled && FreeSVGStudio.canStudy(artConsent.story) && standaloneReviewConfiguration==filmConfigurationID) else {assistantNote("边画边看仅能从专用授权入口启动。");return}
            await runFreeSVG(cmd,visual:artConsent.enabled,prompt:raw,studyStyle:studyStyle);return
        }
        if let cmd = ArtStudio.Command.parse(artConsent.story) {
            answered = true
            guard inChat, !input.preview, !localOnly else {
                let note = "独立原画请在对话中使用已配置的模型 API；未发送或改动画布。"
                if inChat { assistantNote(note) } else { showToast(note) }
                return
            }
            // A transcript, a pasted marker, or an old draft is not fresh approval to send pixels.
            guard !artConsent.enabled || standaloneReviewConfiguration == filmConfigurationID else {
                assistantNote("发送原画给模型审片前，需要在「独立原画 → 审片并生成独立原画」重新确认本次授权。"); return
            }
            guard studyStyle==nil || (artConsent.enabled && ArtStudio.canStudy(cmd) && standaloneReviewConfiguration==filmConfigurationID) else {assistantNote("原生边画边看须从三遍精制的专用授权入口启动。");return}
            guard !autoPortrait || (ArtStudio.canAutoPortrait(cmd) && artConsent.enabled && studyStyle != nil && standaloneReviewConfiguration==filmConfigurationID) else {assistantNote("自动选焦、修前/修后对照须从人物专用入口重新授权。");return}
            await runArtStudio(cmd, visual:artConsent.enabled, prompt:raw,studyStyle:studyStyle,autoPortrait:autoPortrait,pairedPortrait:pairedPortrait,wardrobePortrait:wardrobePortrait)
            return
        }
        #endif

        // Use only the literal user request. A plan, repeated suggestion or
        // rewritten follow-up cannot evict frames or change playback mode.
        let cacheGoal = DirectorRequest.explicitAgentGoal(prompt) ?? prompt
        if let request = StudioPreviewCacheRequest.parse(DirectorRequest.withoutLocalPrefix(cacheGoal)) {
            answered = true
            let reply = applyPreviewCache(request, preview:input.preview)
            if inChat { assistantNote(reply) } else { showToast(reply) }
            return
        }

        if let immediate, !input.preview {
            answered = true
            let message = executeImmediateEditorCommand(immediate)
            DiagLog.note("制作", "本地基础指令 · " + String(describing: immediate))
            if inChat { assistantNote(message) } else { showToast(message) }
            return
        }
        if inChat, !input.preview, ["1", "2", "3", "4", "5", "选1", "选2", "选3", "选4", "选5"].contains(ImmediateEditorCommand.normalized(text)) {
            // A bare number is never independent permission to change a document.
            answered = true
            assistantNote("请直接说要执行的选项内容，我不会猜测或修改画布。")
            return
        }

        // Source labels are local data, even when an Agent prefix is present.
        // This small readout belongs in the conversation and must not open a
        // modal or fall through to film, file or cloud routing.
        // Only a literal user goal can select an offline edit. In particular
        // never unwrap an Agent prefix from a generated follow-up or a batch.
        let literalAgent = text == prompt ? DirectorRequest.explicitAgentGoal(prompt) : nil
        let stepInspection = literalAgent.map { localOnly ? DirectorRequest.withoutLocalPrefix($0) : $0 } ?? text
        if (literalAgent != nil || text == prompt), stepInspection == "查看本机指令" {
            answered = true
            if inChat { assistantNote(AnimationAgent.localHelp) } else { showToast(AnimationAgent.localHelp) }
            return
        }
        // Explicit bounded tool dialogue must be claimed before legacy
        // rendering, file, director or generic context-bearing routes.
        // Agent：工具对话 is the same restricted *model API* protocol, not
        // permission to send a generic prompt, history or real target names.
        // Normalise politeness only for the restricted parsers. This
        // prevents a conventional “请” from bypassing their anonymous wire
        // route; it does not rewrite generic Agent goals or film stories.
        let boundedToolInput = stepInspection.replacingOccurrences(
            of:#"^(?:(?:请帮我|请帮忙|请你|麻烦你|帮我|烦请|请|麻烦)[\s，,：:]*){1,3}"#,
            with:"",options:.regularExpression)
        if StudioToolSession.claims(boundedToolInput) {
            defer {
                if !answered, inChat, documentEpoch == epoch, activeChatSessionID == taskID, pendingStudioReview == nil {
                    assistantNote(StudioToolSession.stopped)
                }
            }
            func reply(_ message:String) {
                answered = true
                if inChat { assistantNote(message) } else { showToast(message) }
            }
            guard !localOnly, effectivePlannerKind == .cloud else { reply(StudioToolSession.unavailable); return }
            do {
                let message = try await runStudioToolSession(boundedToolInput,inChat:inChat,settingsMatch:settingsCheck())
                guard documentEpoch == epoch, activeChatSessionID == taskID, !Task.isCancelled else { return }
                reply(message)
            } catch {
                guard documentEpoch == epoch, activeChatSessionID == taskID, !Task.isCancelled, !(error is CancellationError),
                      (error as? URLError)?.code != .cancelled else { return }
                if let problem = error as? StudioToolSession.Problem { reply(problem.localizedDescription) }
                else if error is StudioDispatch.Problem { reply(StudioToolSession.Problem.invalid.localizedDescription) }
                else { reply(planningError(error)) }
            }
            return
        }

        // Only the original user text may initiate a frame-copy preview.
        // Never take this request from a rewritten follow-up or model plan.
        if let exact = Self.frameCopyIntent(prompt) {
            answered = true
            let reply: String
            if !exact { reply = StudioFrameCopyRequest.help }
            else if input.preview { reply = "已识别复制当前渲染帧。预演不渲染、不改剪贴板。" }
            else { reply = requestRenderedFrameCopy(inChat:inChat) }
            if inChat { assistantNote(reply) } else { showToast(reply) }
            return
        }
        let pointInspection = stepInspection.hasPrefix(StudioWorkspaceReadback.pointInspectionCommand)
        if pointInspection || StudioWorkspaceReadback.isStepInspection(stepInspection) {
            answered = true
            let request = StudioDiscovery.localPlan(stepInspection)
            let reply = request?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                request?.reply ?? (pointInspection ? StudioWorkspaceReadback.pointInspectionHelp : StudioWorkspaceReadback.stepInspectionHelp)
            if inChat { assistantNote(reply) } else { showToast(reply) }
            return
        }

        if stepInspection == "检查母片恢复" {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ?? "当前没有母片恢复计划。"
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if stepInspection.hasPrefix("检查母片留黑") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterLift.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterLift.claims(stepInspection), StudioMasterLift.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterLift.help) } else { showToast(StudioMasterLift.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片插入") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterInsertSpan.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterInsertSpan.claims(stepInspection), StudioMasterInsertSpan.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterInsertSpan.help) } else { showToast(StudioMasterInsertSpan.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片移段") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterRelocate.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterRelocate.claims(stepInspection), StudioMasterRelocate.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterRelocate.help) } else { showToast(StudioMasterRelocate.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片覆盖") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterOverwrite.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterOverwrite.claims(stepInspection), StudioMasterOverwrite.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterOverwrite.help) } else { showToast(StudioMasterOverwrite.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片波纹") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterExtract.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterExtract.claims(stepInspection), StudioMasterExtract.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterExtract.help) } else { showToast(StudioMasterExtract.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片滑动") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterSlip.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterSlip.claims(stepInspection), StudioMasterSlip.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterSlip.help) } else { showToast(StudioMasterSlip.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片滑移") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterSlide.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterSlide.claims(stepInspection), StudioMasterSlide.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterSlide.help) } else { showToast(StudioMasterSlide.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片切点") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterRoll.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterRoll.claims(stepInspection), StudioMasterRoll.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterRoll.help) } else { showToast(StudioMasterRoll.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片声音") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterSoundTake.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterSoundTake.claims(stepInspection), StudioMasterSoundTake.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterSoundTake.help) } else { showToast(StudioMasterSoundTake.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查母片画面") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioMasterPicture.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioMasterPicture.claims(stepInspection), StudioMasterPicture.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioMasterPicture.help) } else { showToast(StudioMasterPicture.help,error:true) }
            return
        }
        if stepInspection.hasPrefix("检查单镜构图") {
            answered = true
            let query = StudioDiscovery.localPlan(stepInspection)
            let note = query?.actions.first.map { StudioDiscovery.answer($0,in:project,at:playhead) } ??
                query?.reply ?? StudioShotFraming.help
            if inChat { assistantNote(note) } else { showToast(note) }
            return
        }
        if StudioShotFraming.claims(stepInspection), StudioShotFraming.command(stepInspection) == nil {
            answered = true
            if inChat { assistantNote(StudioShotFraming.help) } else { showToast(StudioShotFraming.help,error:true) }
            return
        }

        // Missing model credentials are not an instruction to switch to a fixed shortcut.
        let useLocalAgent = literalAgent != nil && localOnly
        if useLocalAgent, let action = AnimationAgent.localReviewAction(stepInspection) {
            answered = true
            let message:String
            do {
                try await prepareLocalAgentReview(stepInspection,action:action,inChat:inChat,settingsMatch:settingsCheck())
                message = "本机快捷指令已核对修改前后的数据。请查看预演，确认后才会应用。未调用模型 API。"
            } catch {
                guard documentEpoch == epoch, activeChatSessionID == taskID else { return }
                message = Task.isCancelled ? "已取消，未应用修改。" :
                    "本机快捷指令无法完成预演。请检查编辑对象、参数和当前工程状态。未调用模型 API，工程未改动。"
            }
            if inChat { assistantNote(message) } else { showToast(message,error:pendingStudioReview == nil) }
            return
        }

        if StudioStereoRecipe.claims(stepInspection) {
            // Refuse malformed, mixed or impossible requests before a model
            // can substitute otherwise valid but unrequested export options.
            guard let recipe = StudioStereoRecipe.literal(stepInspection) else {
                answered = true
                if inChat { assistantNote(StudioStereoRecipe.help) } else { showToast(StudioStereoRecipe.help,error:true) }
                return
            }
            do {
                let (_,plan) = try recipe.production(in:project)
                if AnimationAgent.goal(text) == nil || useLocalAgent {
                    answered = true
                    let reply: String
                    if input.preview {
                        reply = "立体 TIFF 预检：第 \(plan.range.lowerBound) 到 \(plan.range.upperBound-1) 帧，\(plan.images) 张。没有写入文件。"
                    } else { reply = presentStudioHandoff(recipe.action,inChat:inChat) }
                    if inChat { assistantNote(reply) } else { showToast(reply) }
                    return
                }
            } catch {
                answered = true
                if inChat { assistantNote(error.localizedDescription) } else { showToast(error.localizedDescription,error:true) }
                return
            }
        }

        // Exact dry-take IDs/timing rows are local authoring data. Claim bad
        // syntax as well, before the Agent, generic model or project context.
        if stepInspection != "导入口型切换表", StudioVisemeTake.tableClaims(stepInspection) {
            answered = true
            if inChat { assistantNote(StudioVisemeTake.datHelp) } else { showToast(StudioVisemeTake.datHelp) }
            return
        }
        if StudioVisemeTake.claims(stepInspection) {
            answered = true
            func reply(_ message:String) {
                if inChat { assistantNote(message) } else { showToast(message) }
            }
            if stepInspection == "检查干声口型" { reply(StudioVisemeTake.inspect(project)); return }
            guard !portableMediaConflict, !inputActive, !baking, !filmAgent.isRunning,
                  fileDeskSession.active == nil else {
                reply("请先完成当前录音、制作或导出。"); return
            }
            do {
                let edit = try StudioVisemeTake(stepInspection).prepare(project)
                guard let review = StudioReview(edit,original:project,epoch:epoch,revision:version,request:"导入干声口型",
                                                at:playhead,inChat:inChat,wasPlaying:isPlaying)
                else { throw StudioVisemeTake.Problem.review }
                pause(); pendingStudioReview = review
            } catch { reply(error.localizedDescription) }
            return
        }

        // Only the literal user request can grant a single cut-time hold.
        // Never send names to a planner, even with an explicit Agent prefix.
        let holdRequest = DirectorRequest.withoutLocalPrefix(cacheGoal)
        if StudioRigHold.claims(holdRequest) {
            answered = true
            func refuse(_ message:String) {
                if inChat { assistantNote(message) } else { showToast(message,error:true) }
            }
            guard StudioRigHold.command(holdRequest) != nil else { refuse(StudioRigHold.help); return }
            guard !portableMediaConflict, !inputActive, !baking, !filmAgent.isRunning,
                  fileDeskSession.active == nil else { refuse("请先完成当前录音、制作或导出。"); return }
            let source = project
            let worker = Task.detached(priority:.userInitiated) {
                try StudioRigHold.prepare(holdRequest,project:source)
            }
            let outcome = await withTaskCancellationHandler(operation:{ await worker.result },onCancel:{ worker.cancel() })
            guard !Task.isCancelled, documentEpoch == epoch, activeChatSessionID == taskID else { return }
            do {
                let edit = try outcome.get()
                guard revision == version, project == source, pendingStudioReview == nil, pendingStudioHandoff == nil,
                      !portableMediaConflict, !inputActive, !baking, !filmAgent.isRunning, fileDeskSession.active == nil,
                      let review = StudioReview(edit,original:source,epoch:epoch,revision:version,request:holdRequest,
                                                at:playhead,inChat:inChat,wasPlaying:isPlaying)
                else { refuse("工程状态已变，请重新预演动作定格。"); return }
                pause(); pendingStudioReview = review
            } catch { refuse(error.localizedDescription) }
            return
        }

        // Existing exact selections and malformed requests stay local.
        // For explicit Agent reseeds, preflight before sending frame numbers (never pictures).
        let trackingRequest = DirectorRequest.withoutLocalPrefix(boundedToolInput)
        if StudioProduction.localWindow(trackingRequest) {
            answered = true
            func refuse(_ message:String) {
                if inChat { assistantNote(message) } else { showToast(message,error:true) }
            }
            guard let action = StudioProduction.windowCommand(trackingRequest) else {
                refuse(StudioProduction.windowHelp); return
            }
            guard !portableMediaConflict, !inputActive, !baking, !filmAgent.isRunning, fileDeskSession.active == nil else {
                refuse("请先完成当前录音、制作或导出。"); return
            }
            let source = project
            let needsModel = literalAgent != nil && !localOnly && StudioProduction.trackingSelection(action)?.reseed != nil
            let settingsMatch = settingsCheck(), model = selectedAgentModel
            let selected = selection.layerID, scope = chatCloudScope, playing = isPlaying
            if needsModel {
                guard model != nil else { refuse(AnimationAgent.needsModel); return }
                guard !FilmAgentStory.requiresOffline(trackingRequest),
                      !ChatTaskPrivacy.sensitive(trackingRequest,keys:[cloudAPIKey,miMoAPIKey]) else {
                    refuse("请去除敏感内容或使用只用本机指令。未发送或修改工程。"); return
                }
            }
            var plan = PlanSpec(); plan.title = "区间运动跟踪"; plan.actions = [action]
            let edit = await PreparedPlan.prepareForEditor(plan,project:source,at:playhead)
            guard !Task.isCancelled, documentEpoch == epoch, activeChatSessionID == taskID else { return }
            guard revision == version, project == source, !portableMediaConflict, !inputActive, !baking,
                  !filmAgent.isRunning, fileDeskSession.active == nil,
                  let review = StudioReview(edit,original:source,epoch:epoch,revision:version,request:trackingRequest,
                                            at:playhead,inChat:inChat,wasPlaying:isPlaying)
            else { refuse(edit.failure ?? "请检查选点及跟踪区间，未改动工程。"); return }
            if needsModel, let model {
                func current() -> Bool {
                    !Task.isCancelled && documentEpoch == epoch && activeChatSessionID == taskID &&
                    revision == version && project == source && settingsMatch() && selectedAgentModel == model &&
                    scope == chatCloudScope && selection.layerID == selected && (playing || currentTime == playhead) &&
                    !portableMediaConflict && !inputActive && !baking && !filmAgent.isRunning &&
                    fileDeskSession.active == nil && pendingStudioReview == nil && pendingStudioHandoff == nil
                }
                guard current() else { return }
                if inChat { assistantNote("本机已核验重选点。仅把运动方式和三个帧号交给模型 API 规划，不发送画面、坐标或图层名。") }
                do { try await proposeTrackingReseed(action,model:model) }
                catch {
                    if current() { refuse("模型未按指定方式、范围和重选帧返回唯一工具调用，未修改工程。") }
                    return
                }
                guard current() else { return }
            }
            pause(); pendingStudioReview = review
            return
        }
        if StudioRigGroupEdit.claims(stepInspection) {
            func reply(_ message:String) {
                if inChat { assistantNote(message) } else { showToast(message,error:true) }
            }
            guard let a = StudioRigGroupEdit.command(stepInspection) else {
                answered = true; reply(StudioRigGroupEdit.help); return
            }
            // A bare or local-only request never discloses names to a model.
            if StudioRigGroupEdit.claims(text) || localOnly {
                answered = true
                let source = project
                var plan = PlanSpec(); plan.title = StudioRigGroupEdit().title; plan.actions = [a]
                let edit = await PreparedPlan.prepareForEditor(plan,project:source,at:playhead)
                guard !Task.isCancelled, documentEpoch == epoch, activeChatSessionID == taskID else { return }
                guard revision == version, project == source,
                      let review = StudioReview(edit,original:source,epoch:epoch,revision:version,request:stepInspection,
                                                at:playhead,inChat:inChat,wasPlaying:isPlaying)
                else { reply(edit.failure ?? "工程已变动或无法编辑骨架组，未改动。"); return }
                pause(); pendingStudioReview = review
                return
            }
        }
        if StudioLayerCompUpdate.claims(stepInspection) {
            func reply(_ message:String) {
                if inChat { assistantNote(message) } else { showToast(message,error:true) }
            }
            guard let a = StudioLayerCompUpdate.command(stepInspection) else {
                answered = true; reply(StudioLayerCompUpdate.help); return
            }
            if StudioLayerCompUpdate.claims(text) {
                // Bare literal is fully local even with a configured cloud.
                // A preset name containing other routing keywords is data.
                answered = true
                let source = project
                guard let row = StudioLayerCompUpdate.Row(a,in:source) else {
                    reply("没有找到该名称的唯一图层组合，或没有可记录的图层。"); return
                }
                guard !row.matches else {
                    reply("图层组合已与当前显隐一致，未改动。"); return
                }
                var plan = PlanSpec(); plan.title = StudioLayerCompUpdate().title; plan.actions = [a]
                let edit = await PreparedPlan.prepareForEditor(plan,project:source,at:playhead)
                guard !Task.isCancelled, documentEpoch == epoch, activeChatSessionID == taskID else { return }
                guard revision == version, project == source,
                      let review = StudioReview(edit,original:source,epoch:epoch,revision:version,request:text,
                                                at:playhead,inChat:inChat,wasPlaying:isPlaying)
                else { reply(edit.failure ?? "工程已变动或无法更新该组合，未改动。"); return }
                pause(); pendingStudioReview = review
                return
            }
        }
        // Claim even a malformed dispatch before any director, trace, generic
        // planner or fallback sees a project title in the original prompt.
        let reservedRigEdit = StudioWorkspace.reservesRigRouter(text)
        let dispatchBody = literalAgent == nil ? text : boundedToolInput
        let dispatchWords = dispatchBody.replacingOccurrences(of:#"《[^《》]*》"#,with:"《》",options:.regularExpression)
        // A generic Agent wrapper must not send private project labels in
        // an explicitly intended dispatch. Nested/malformed dispatches
        // still go through the restricted parser and fail before networking.
        let mayDispatch = literalAgent == nil || StudioDispatch.claims(dispatchWords)
        if !reservedRigEdit, mayDispatch, let dispatchInput = StudioRun.dispatchInput(dispatchBody) {
            defer {
                // An interrupted transport is not an answer. Leave the
                // original draft for retry, without overwriting later input.
                if !answered, inChat, documentEpoch == epoch, pendingStudioHandoff == nil {
                    assistantNote("调度已取消，没有启动渲染或更改引用。")
                }
            }
            func reply(_ message:String) {
                answered = true
                if inChat { assistantNote(message) } else { showToast(message) }
            }
            guard !localOnly, effectivePlannerKind == .cloud else { reply(StudioDispatch.unavailable); return }
            guard !input.preview, let dispatch = StudioDispatch(dispatchInput) else { reply(StudioDispatch.usage); return }
            do {
                let message = try await proposeDispatchedRun(dispatch,inChat:inChat,settingsMatch:settingsCheck())
                guard documentEpoch == epoch, !Task.isCancelled else { return }
                reply(message)
            } catch {
                guard documentEpoch == epoch, !Task.isCancelled, !(error is CancellationError),
                      (error as? URLError)?.code != .cancelled else { return }
                if let problem = error as? StudioRun.Problem { reply(problem.localizedDescription) }
                else if error is StudioDispatch.Problem { reply(StudioDispatch.rejected) }
                else { reply(planningError(error)) }
            }
            return
        }

        let agentGoal = AnimationAgent.goal(text)
        let agentFilm = agentGoal.map { AnimationAgent.isReadOnlyGoal($0) || StudioWorkspace.reservesRigRouter($0) || StudioStereoRecipe.claims($0) || StudioLayerCompUpdate.claims($0) || StudioRigGroupEdit.claims($0) } == true
            ? nil : DirectorRequest.agentFilmBrief(text)
        if let goal = agentGoal, agentFilm == nil {
            answered = true
            let outerWords = FilmAgentStory.routingBrief(goal).replacingOccurrences(
                of:#"《[^《》]*》|“[^”]*”|「[^」]*」"#,with:"",options:.regularExpression)
            if outerWords.replacingOccurrences(of:#"\s+"#,with:"",options:.regularExpression).contains("工具对话") {
                if inChat { assistantNote(StudioToolSession.usage) }
                else { showToast(StudioToolSession.usage,error:true) }
                return
            }
            if FilmAgentStory.storyBody(goal) != nil {
                let message = "未能确认成片要求。请核对剧情、引号和预演选项，未发送或制作。"
                if inChat { assistantNote(message) } else { showToast(message,error:true) }
                return
            }
            if !AnimationAgent.isReadOnlyGoal(goal), !StudioStereoRecipe.claims(goal), !StudioLayerCompUpdate.claims(goal), !StudioRigGroupEdit.claims(goal),
               let request = StudioDirectory.localRequest(goal) ?? StudioDirectory.handoff(goal)?.plan {
                let message = input.preview ? (request.actions.isEmpty ? request.reply : "已识别本机操作，预演不会打开面板或执行。") :
                    (request.actions.first.map { presentStudioHandoff($0,inChat:inChat) } ?? request.reply)
                if inChat { assistantNote(message) } else { showToast(message) }
                return
            }
            // The directory above accepts one exact action, not a local
            // zero-action refusal. Never let a rejected file request (and
            // possibly its source path) fall through to a model request.
            if StudioTool.reservesMohoFile(goal) {
                if inChat { assistantNote(StudioTool.mohoFileHelp) }
                else { showToast(StudioTool.mohoFileHelp,error:true) }
                return
            }
            guard !localOnly else {
                if inChat { assistantNote(AnimationAgent.unmatchedLocal) }
                else { showToast(AnimationAgent.unmatchedLocal,error:true) }
                return
            }
            do {
                if let message = try await runAnimationAgent(goal,inChat:inChat,preview:input.preview,settingsMatch:settingsCheck()) {
                    if inChat { assistantNote(message) } else { showToast(message) }
                }
            } catch {
                guard documentEpoch == epoch, activeChatSessionID == taskID else { return }
                let message = Task.isCancelled ? "Agent 已取消，未提交临时改动。" :
                    (error is StudioToolSession.Problem ? error.localizedDescription : planningError(error)) + " Agent 未提交临时改动。"
                if inChat { assistantNote(message) } else { showToast(message,error:true) }
            }
            return
        }

        // Claim local, user-authored requests before director / network routing.
        // A malformed command must not fall through to a cloud planner.
        if StudioVideoFace.claims(text) {
            answered = true
            func reply(_ message:String) {
                if inChat { assistantNote(message) } else { showToast(message) }
            }
            guard exportTask == nil, !renderQueue.isRunning, !isRecording else {
                reply("请先完成录音或导出。"); return
            }
            do {
                let source = project
                let request = try StudioVideoFace(text,in:source,at:playhead,selected:selection.layerID)
                let detector:VideoFace.Detector
                #if ANIMUSE_CONTROLLER_HOST
                detector = videoFaceDetector ?? { _,_ in throw VideoFace.Issue.unavailable }
                #else
                detector = { try VideoFace.detect($0,index:$1) }
                #endif
                if inChat { assistantNote("正在本机分析参考序列，完成后请核对表情。") }
                let edit = try await request.prepare(source,at:playhead,detector:detector)
                guard !Task.isCancelled, documentEpoch == epoch else { return }
                guard revision == version, pendingStudioReview == nil, pendingStudioHandoff == nil,
                      !isRecording, exportTask == nil, !renderQueue.isRunning,
                      let review = StudioReview(edit,original:source,epoch:epoch,revision:version,
                                                request:text,at:playhead,inChat:inChat,wasPlaying:isPlaying)
                else { throw FacePerformance.Issue.stale }
                pause()
                pendingStudioReview = review
            } catch {
                guard !Task.isCancelled, documentEpoch == epoch else { return }
                reply(error.localizedDescription)
            }
            return
        }

        let trace = ProductionTrace()
        trace.begin(text,route:inChat ? "聊天" : "工具面板")
        defer { trace.step(answered ? "本轮已处理" : "已取消或状态已变化") }
        if !reservedRigEdit, DirectorRequest.routes(text) {
            answered = true
            guard exportTask == nil, !isRecording else { showToast("请先完成录音或导出。"); return }
            let filmText = agentFilm ?? text
            if agentFilm != nil {
                guard !portableMediaConflict, !inputActive, !baking, !filmAgent.isRunning,
                      fileDeskSession.active == nil else {
                    if inChat { assistantNote("请先结束其他编辑、录音或导出。") }
                    else { showToast("请先结束其他编辑、录音或导出。",error:true) }
                    return
                }
            }
            let previewOnly = !inChat || input.preview || DirectorRequest.requestsPreviewOnly(filmText)
            // A tool-panel submission is preview-only even for untimed
            // narration, ordinary paragraph dialogue and malformed cues.
            // Keep the complete original prompt until local voice preflight.
            let speechPreview = !inChat && FilmAgentStory.needsSpeechPreview(filmText)
            if inChat || agentFilm != nil || speechPreview {
                trace.step(previewOnly ? "路由 · 对话预演" : "路由 · 对话制作")
                var request = DirectorRequest(brief:filmText,localOnly:localOnly,
                                              requiresModelAPI:!localOnly,trace:trace)
                if let preview=inkPreviewConfiguration {
                    guard inChat,input.preview,previewOnly,!localOnly,agentFilm==nil,
                          filmText==input.prompt,preview==filmConfigurationID,
                          !DirectorVisualConsent.split(filmText).enabled else {
                        showToast("看图改稿预演仅用于当前新小说，未发送。",error:true)
                        return
                    }
                    request.inkReviewConfiguration=preview
                } else if inChat,!localOnly,agentFilm==nil,DirectorVisualConsent.split(filmText).enabled,
                   let ticket=standaloneReviewConfiguration,ticket==filmConfigurationID {
                    request.inkReviewConfiguration=ticket
                }
                await runConversationFilm(request,assets:.init(previewOnly:previewOnly,draft:raw))
            } else {
                trace.step("路由 · 动画导演 · 等待审片")
                let request = DirectorRequest(brief:filmText,localOnly:localOnly,trace:trace)
                editorDirector = request
            }
            return
        }

        // Never expose a copied character, its dependencies or its source
        // document to a planner. Only these exact local commands can read it.
        if ["暂存分支","粘贴分支","镜像粘贴分支","清空分支剪贴板"].contains(where:text.hasPrefix) {
            answered = true
            func reply(_ message:String) {
                if inChat { assistantNote(message) } else { showToast(message) }
            }
            guard text.utf8.count <= 1024 else { reply("请单独发送分支命令。"); return }
            let name = #"([^/\\;；\n\r]{1,80}?)"#
            let n = #"([+-]?[0-9]{1,6}(?:\.[0-9]{1,9})?)"#
            let paste = #"(镜像粘贴分支|粘贴分支)\s+改为\s+"# + name + #"(?:\s+偏移\s*"# + n + #"\s*[,，]\s*"# + n + ")?"
            if let m = StudioPhrases.match(#"暂存分支\s+"# + name,text) {
                guard !input.preview else { reply("暂存不改工程；请直接发送「暂存分支 图层名」。"); return }
                branchClipboard = nil
                guard let layer = StudioActions.exactLayer(m[1],in:project) else { reply("请指定唯一的顶层图层或组。"); return }
                do {
                    let snapshot = try LayerTransfer(layer.id,from:project)
                    branchClipboard = snapshot
                    reply("本窗口已暂存" + snapshot.summary + "。切换工程后可发「粘贴分支 改为 新名字」。")
                } catch { reply(error.localizedDescription) }
            } else if let m = StudioPhrases.match(paste,text), StudioEditorial.name(m[2]), !m[2].contains(" 偏移") {
                guard let snapshot = branchClipboard else { reply("请先在当前窗口「暂存分支 图层名」。"); return }
                do {
                    let offset = m[3].isEmpty ? Vec2.zero : Vec2(Double(m[3]) ?? .nan,Double(m[4]) ?? .nan)
                    let edit = try PreparedPlan(paste:snapshot,title:m[2],offset:offset,mirrored:m[1] == "镜像粘贴分支",
                                                project:project,at:playhead)
                    guard let staged = StudioReview(edit,original:project,epoch:epoch,revision:version,
                                                    request:text,at:playhead,inChat:inChat,wasPlaying:isPlaying)
                    else { throw LayerTransfer.Problem.invalid }
                    pause(); pendingStudioReview = staged
                } catch { reply(error.localizedDescription) }
            } else if text == "清空分支剪贴板", !input.preview {
                branchClipboard = nil; reply("已清空本窗口的分支剪贴板。")
            } else { reply("请单独发送「暂存分支 船」或「镜像粘贴分支 改为 对岸 偏移0,0」。") }
            return
        }

        if qcFollowUp != nil && currentPictureReport == nil {
            answered = true
            if inChat { assistantNote(StudioPictureQC.missing) } else { showToast(StudioPictureQC.missing) }
            return
        }
        // Keep literal calls local, even if cloud discovery is enabled. The
        // same preview, stale-document check and single undo cover all edits.
        if let local = StudioDirectory.localRequest(text) {
            answered = true
            let message = local.actions.first.map { presentStudioHandoff($0,inChat:inChat) } ?? local.reply
            if inChat { assistantNote(message) } else { showToast(message) }
            return
        }
        // Explicit local rig edits must not send names to a provider,
        // even when the configured brain is cloud or the options are invalid.
        let rigLiteral: PlanSpec?
        if StudioWorkspace.rigEditCommands.contains(where:text.hasPrefix) {
            guard let proposal = StudioWorkspace.literalRigPlan(text) else {
                answered = true
                let help = StudioWorkspace.rigEditHelp(text)
                if inChat { assistantNote(help) }
                else { showToast(help,error:true) }
                return
            }
            rigLiteral = proposal
        } else { rigLiteral = nil }
        let keyedRigidPlan:PlanSpec?
        if StudioDynamics.claimsKeyedObstacle(text) {
            guard let exact = StudioPhrases.plan(text),!exact.clearFirst,exact.actions.count == 1,
                  exact.actions.contains(where:StudioDynamics.keyedObstacle) else {
                answered = true
                let help = "请单独写出完整碰撞命令，如「刚体碰撞 推板,球 0到24帧 风0 重力0 反弹0.5 摩擦0 动方:0:0:0 圆:1:0:0」。未修改工程。"
                if inChat { assistantNote(help) }
                else { showToast(help,error:true) }
                return
            }
            keyedRigidPlan = exact
        } else { keyedRigidPlan = nil }
        // A late placement's exact name and editing clock are already
        // authoritatively known. Do not ask a configured cloud to reinterpret
        // the action or inherit the time of a previous conversational turn.
        let latePlacement: PlanSpec?
        let latePlacementHelp = "播放头超过 600 秒时，请逐项指定「动作引用 引用名 暂停／恢复／移除」。不会改动源动作或片长。"
        if playhead > 600, text.hasPrefix("动作引用") {
            guard let exact = StudioPhrases.plan(text), !exact.clearFirst, !exact.actions.isEmpty,
                  exact.actions.allSatisfy(StudioActionEdit.isPlacementState) else {
                answered = true
                if inChat { assistantNote(latePlacementHelp) } else { showToast(latePlacementHelp,error:true) }
                return
            }
            latePlacement = exact
        } else { latePlacement = nil }
        let direct = StudioBatchEdit.command(text) == nil ? nil : StudioWorkflow.parse("制作流程：" + text)
        let literalBatch = rigLiteral ?? keyedRigidPlan ?? latePlacement ?? direct ?? ScenePlanner.cyclePlan(text) ??
            StudioWorkflow.parse(text) ?? StudioBridge.literal(text)
        let job = StudioBridge.automatic(text)
        if job == nil && literalBatch == nil && (text.hasPrefix("智能编排") || text.hasPrefix("工具调用")) {
            answered = true
            if inChat { assistantNote(StudioBridge.usage) } else { showToast(StudioBridge.usage,error:true) }
            return
        }
        let routed = job != nil || literalBatch != nil
        if !routed, let lookup = StudioDiscovery.localPlan(text) {
            answered = true
            let reply = lookup.actions.first.map { presentStudioHandoff($0, inChat: inChat) } ?? lookup.reply
            if inChat { assistantNote(reply) } else { showToast(reply) }
            return
        }
        if !reservedRigEdit, literalBatch == nil, let request = StudioRun.request(job ?? text) {
            answered = true
            let message = await proposeStudioRun(request,inChat:inChat,preview:input.preview)
            guard documentEpoch == epoch, !Task.isCancelled else { return }
            if inChat { assistantNote(message) } else { showToast(message) }
            return
        }
        if !routed, let manual = StudioActions.manualWorkflow(text) {
            answered = true
            if inChat { assistantNote(manual.reply) } else { showToast(manual.reply) }
            return
        }
        let scope: StudioToolScope?
        switch StudioToolScope.parse(text) {
        case .invalid:
            answered = true
            if inChat { assistantNote(StudioToolScope.usage) } else { showToast(StudioToolScope.usage, error:true) }
            return
        case .selected(let selected): scope = selected
        case .ordinary: scope = nil
        }
        if let job, let local = StudioDiscovery.localPlan(job) {
            answered = true
            let reply = local.actions.first.map { presentStudioHandoff($0,inChat:inChat) } ?? local.reply
            if inChat { assistantNote(reply) } else { showToast(reply) }
            return
        }
        if let job, job.isEmpty || job.utf8.count > 1800 || StudioActions.manualWorkflow(job) != nil {
            answered = true
            if inChat { assistantNote(StudioBridge.error) } else { showToast(StudioBridge.error,error:true) }
            return
        }
        let literalNote = literalBatch != nil || (scope == nil && StudioPhrases.containsLiteralNote(job ?? text))
        var kind: PlannerKind = (literalNote || localOnly || StudioShotFraming.claims(text) || StudioMasterPicture.claims(text) || StudioMasterSoundTake.claims(text) || StudioMasterRoll.claims(text) || StudioMasterLift.claims(text) || StudioMasterInsertSpan.claims(text) || StudioMasterRelocate.claims(text) || StudioMasterOverwrite.claims(text) || StudioMasterExtract.claims(text) || StudioMasterSlip.claims(text) || StudioMasterSlide.claims(text)) ? .builtin : effectivePlannerKind
        var settingsMatch = settingsCheck()
        func current() -> Bool {
            guard !Task.isCancelled, documentEpoch == epoch, activeChatSessionID == taskID else { return false }
            guard revision == version, settingsMatch() else {
                showToast("工程或模型设置已更改，这次结果未应用。", error: true)
                return false
            }
            return true
        }
        var notice = ""
        if scope != nil && !literalNote && !localOnly && kind != plannerKind {
            answered = true
            let message = "指定工具的编辑不会自动切换模型。请检查当前模型的配置或改用可用的模型。"
            if inChat { assistantNote(message) } else { showToast(message,error:true) }
            return
        }
        if !literalNote && !localOnly && kind != plannerKind {
            let reason = plannerKind == .cloud ? "请先填写云端密钥。" : "端侧模型暂不可用。"
            guard inChat else { showToast(reason, error: true); return }
            notice = reason + "已改用内置指令。"
        }
        if kind == .cloud {
            if detecting && cloudModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                showToast("正在探测模型，请完成后再发送。")
                return
            }
            if let selected = await ensureCloudModel() {
                // Detection can legitimately resolve Auto to a specific protocol.
                settingsMatch = settingsCheck()
                resolvedCloudModel = selected
            } else {
                guard current() else { return }
                if scope != nil {
                    answered = true
                    let message = "未找到可用模型。指定工具的编辑不会自动切换模型。"
                    if inChat { assistantNote(message) } else { showToast(message,error:true) }
                    return
                }
                guard inChat else { showToast("未找到可用模型，请检查设置。", error: true); return }
                kind = .builtin
                notice = "未找到可用模型，已改用内置指令。"
            }
        }
        guard current() else { return }
        if !notice.isEmpty { trace.step("切换 · "+notice) }
        let lower = text.lowercased()
        let sequential = inChat && !literalNote && ["然后", "接着", "再", "之后", "随后", "最后", "说完", "做完", "then", "after that"].contains { lower.contains($0) }
        let blockStart = inChat && scope == nil && !routed ? (sequential ? lastPlanEnd : lastPlanStart) : playhead
        var context = PlannerContext(project: project, at: blockStart)
        // Never add a conversation to parsing, capability selection, consent,
        // explicit studio calls, file requests or local-only instructions.
        let ordinary = inChat && !localOnly && !literalNote && !routed && !input.preview &&
            scope == nil && qcFollowUp == nil && !FilmAgentStory.requiresOffline(text) &&
            !FilmAgentStory.hasVoiceRequest(text) && StudioDirectory.localRequest(text) == nil &&
            StudioActions.manualWorkflow(text) == nil
        let destination = ordinary && ChatTaskPrivacy.eligible(text,keys:[cloudAPIKey,miMoAPIKey])
            ? taskDestination(kind) : nil
        context.taskContext = taskReference(destination)
        context.studioHints.insert(contentsOf: StudioDiscovery.namedHints(for: text, in: project), at: 0)
        context.addEditorSelection(project, layerID: selection.layerID, point: selectedPoint, at: blockStart)
        context.scene = SceneSummary.describe(project)
        if let receipt = lastStudioReceipt, receipt.matches(epoch,version) {
            context.studioHints.insert(receipt.hint,at:0)
        }
        addPictureHints(to:&context, followUp:qcFollowUp)
        let attempts = inChat && scope == nil && !routed ? 3 : 1

        func finish(_ reply: String, error: Bool = false, presets: [String] = []) {
            let message = notice.isEmpty ? reply : notice + "\n" + reply
            answered = true
            trace.step(error ? "计划未执行" : "已回复",failed:error)
            if inChat {
                assistantNote(message)
                let next = ChatPlanner.suggestions(after: presets)
                if !next.isEmpty { suggestions = next }
            } else {
                showToast(message, error: error)
            }
        }

        for pass in 0..<attempts {
            guard current() else { return }
            let modelLabel = kind == .cloud ? ProductionTrace.token(resolvedCloudModel) : "本地"
            trace.step("规划 · \(kind.rawValue) · \(modelLabel) · 第 \(pass+1) 次")
            var plan: PlanSpec
            do {
                if let literalBatch {
                    plan = literalBatch
                } else if let job, kind != .cloud {
                    let response = try await chatPlanner(kind).plan(prompt:job,context:context)
                    plan = StudioToolScope(ids:response.actions.map(\.preset),body:job).checked(response)
                } else if let scope, kind == .builtin {
                    plan = scope.checked(try await chatPlanner(kind).plan(prompt:scope.body, context:context))
                } else {
                    plan = try await chatPlanner(kind).plan(prompt:text, context:context)
                }
            } catch {
                guard current(), !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
                let message = planningError(error)
                if kind == .cloud { trace.step("云端诊断 · " + CloudWire.errorDiagnostic(error), failed: true) }
                trace.step(kind.rawValue+" · "+message,failed:true)
                if kind != .builtin && pass + 1 < attempts {
                    kind = .builtin
                    trace.step("请求失败，改用内置指令")
                    context.feedback = []
                    context.taskContext = ""
                    notice = message + "已改用内置指令。"
                    continue
                }
                finish(message, error: true)
                return
            }
            guard current() else { return }
            trace.plan(plan,engine:kind.rawValue)
            // A historic brief is never current permission for destructive
            // operations, app effects, file access or speech. Explicit control
            // requests bypass task history and retain the original routing.
            if !context.taskContext.isEmpty && ChatTaskPrivacy.replaysControl(
                presets:plan.actions.map(\.preset),clear:plan.clearFirst,current:text
            ) {
                finish("历史要求不会自动执行。请单独指出本轮要执行的操作。",error:true)
                return
            }
            // A saved project cannot be replaced by a named template any more:
            // only a blank document may be created from a plan.
            if plan.actions.contains(where: { $0.preset == "project" && $0.text.lowercased() == "new" && !["","blank"].contains($0.shape.lowercased()) }) {
                finish("没有可套用的工程模板。请使用空白工程，再让 AI 绘制原创图层或打开动画导演。", error: true)
                return
            }
            let retry = kind != .builtin && pass + 1 < attempts
            if plan.actions.isEmpty {
                // A legitimate answer or clarifying question must not trigger another billable request.
                if !plan.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if kind != .builtin, !plan.clearFirst {
                        rememberTaskRequest(text,result:.discussed,destination:destination)
                    }
                    finish(scope == nil ? plan.reply : "未应用工程改动。\n" + plan.reply)
                } else if retry {
                    context.feedback = ["No actions matched. Return a complete plan, or a clarifying reply."]
                    continue
                } else {
                    finish(inChat ? misunderstood() : "没有识别到动作。" + (kind == .builtin ? " " + BuiltInPlanner.helpText : ""), error: true)
                }
                return
            }

            if let scope, !scope.permits(plan) { finish(StudioToolScope.refused,error:true); return }
            if job != nil, kind == .cloud, !plan.clearFirst, plan.actions.count == 1,
               let only = plan.actions.first, StudioDirectory.single.values.contains(only) {
                finish(presentStudioHandoff(only,inChat:inChat))
                return
            }
            if routed && !StudioBridge.allowed(plan) { finish(StudioBridge.error,error:true); return }
            if scope == nil && !routed && inChat && !literalNote && (lower.contains("从头") || lower.contains("重新做")) { plan.clearFirst = true }
            let review = StudioReview.required(plan, explicit: routed || scope != nil || input.preview || qcFollowUp != nil, project: project)
            if review && plan.actions.contains(where: { ActionApplier.appPresets.contains($0.preset) }) {
                finish("预演只支持当前工程的编辑。请将导出、文件操作等分开发送。", error: true)
                return
            }
            let creating = plan.actions.first { $0.preset == "project" && $0.text.lowercased() == "new" }
            let base: Project
            if let creating {
                // Never apply a combined “new project + edit” to the previous document.
                guard let fresh = Self.chatDocument(creating.shape) else {
                    finish("只允许新建空白工程，后续操作未执行。", error: true)
                    return
                }
                base = fresh
                plan.actions.removeAll { $0.preset == "project" && $0.text.lowercased() == "new" }
            } else {
                base = project
            }
            let at = creating != nil || (inChat && plan.clearFirst) ? 0 : blockStart
            if max(playhead,blockStart) > 600,
               plan.actions.contains(where:{ $0.preset == StudioActionEdit.placement.rawValue }),
               latePlacement?.actions != plan.actions {
                finish(latePlacementHelp,error:true)
                return
            }
            if routed || scope != nil {
                for action in plan.actions where action.preset == "remove" {
                    let hits = base.layers.filter { $0.name == action.target }.count + base.bones.filter { $0.name == action.target }.count
                    let resolved = TargetResolver.bone(action.target,in:base)?.name ??
                        TargetResolver.layer(action.target,in:base)?.name
                    guard hits == 1, resolved == action.target else { finish("请指定唯一且完整的待删除名称。",error:true); return }
                }
            }
            let prepared = await PreparedPlan.prepareForEditor(plan, project: base, at: at)
            guard current() else { return }
            for (i,item) in prepared.report.items.prefix(32).enumerated() {
                let status = item.isOK ? "通过" : String(item.status.prefix(60))
                trace.step("预检 #\(i+1) · \(ProductionTrace.token(item.action.preset)) · \(status)",failed: !item.isOK)
            }
            if let failure = prepared.failure {
                if retry && !plan.actions.contains(where: { $0.preset == "track_motion" || $0.preset == "vector_bucket" || StudioSequence.kind($0) != nil }) {
                    context.feedback = prepared.report.items.map(\.correction)
                    continue
                }
                finish(failure, error: true)
                return
            }
            guard current() else { return }
            if review {
                guard let staged = StudioReview(prepared, original: base, epoch: epoch, revision: version,
                                                request: text, at: at, inChat: inChat, wasPlaying: isPlaying)
                else { finish("无法验证预演工程，原动画没有改动。", error: true); return }
                pause()
                answered = true
                pendingStudioReview = staged
                if let destination, kind != .builtin { chatTaskReview = (staged.id,destination) }
                trace.step("等待预演确认")
                if !notice.isEmpty {
                    if inChat { assistantNote(notice) } else { showToast(notice) }
                }
                return
            }
            // There is no suspension between the final validation and the single commit.
            if creating != nil {
                guard createDocument(prepared.editedProject ?? base,carryingChat:inChat) else {
                    finish("新建工程失败，后续操作未执行。", error: true)
                    return
                }
                fitView()
                play()
            }
            if let result = prepared.editedProject {
                if creating == nil {
                    guard installChatDraft(result,from:base,label:text) else {
                        finish("实时角色引用或工程状态已变化，没有应用本次编辑。",error:true)
                        return
                    }
                    changed()
                } else {
                    history.record(current:base,time:currentTime,label:text,coalesce:0)
                }
                lastReport = prepared.report
                lastPlan = prepared.scene
                lastPlanStart = at
                let end = max(at, prepared.report.end)
                lastPlanEnd = prepared.scene.clearFirst || !inChat ? end : max(lastPlanEnd, end)
                if inChat || !isPlaying { scrub(to: min(at, project.duration)) }
                if inChat && !isPlaying { play() }
            }

            trace.step("提交 · 编辑=\(prepared.editedProject != nil) · 新建=\(creating != nil) · 附加操作=\(prepared.effects.count)")
            if kind != .builtin, prepared.editedProject != nil, prepared.effects.isEmpty {
                rememberTaskRequest(text,result:.edited,destination:destination)
            }
            let notes = performChatEffects(prepared.effects, inChat: inChat)
            guard !inChat || (activeChatSessionID == taskID && (documentEpoch == epoch || creating != nil)) else { return }
            var reply = plan.reply
            if !inChat && prepared.editedProject != nil {
                reply = "✓ " + (plan.title.isEmpty ? "已生成动画" : plan.title) + " · " + prepared.report.summary
            } else if prepared.editedProject != nil && (reply.isEmpty || !prepared.effects.isEmpty ||
                                                         prepared.scene.actions.contains(where:{ $0.preset == "cycle" })) {
                reply = ChatPlanner.summary(for: prepared.report)
            }
            // App-side results (save/export etc.) take precedence over model claims.
            if !notes.isEmpty { reply = prepared.editedProject == nil ? notes : reply + "\n" + notes }
            if creating != nil { reply = reply.isEmpty ? "新建好了，告诉我角色要做什么。" : "已新建工程。\n" + reply }
            finish(reply.isEmpty ? "好的。" : reply, presets: plan.actions.map { $0.preset })
            return
        }
    }

    /// Called solely with bytes from the user's current Files selection.
    /// Static command/title only in history; the source table stays transient.
    func stageConversationSwitchTable(_ raw: String, bytes: Data) throws {
        guard !Task.isCancelled, !portableMediaBusy, pendingStudioHandoff == nil, !inputActive,
              !baking, !filmAgent.isRunning, fileDeskSession.active == nil else { throw StudioVisemeTake.Problem.review }
        let original = project
        let command = DirectorRequest.withoutLocalPrefix(raw)
        let text = DirectorRequest.explicitAgentGoal(command) ?? command
        let edit = try StudioVisemeTake.prepareTable(bytes,request:text,in:original)
        guard let review = StudioReview(edit,original:original,epoch:documentEpoch,revision:revision,
                                        request:"导入口型切换表",at:currentTime,inChat:true,wasPlaying:isPlaying)
        else { throw StudioVisemeTake.Problem.review }
        pause()
        pendingStudioReview = review
    }

    /// Record undo only after the exact prepared value survived publication.
    /// Native observers are not a substitute for preflight; this also catches
    /// any unexpected invariant mismatch without a success receipt.
    private func installChatDraft(_ result:Project, from base:Project, label:String) -> Bool {
        guard project == base else { return false }
        let start = currentTime
        project = result
        guard project == result else { project = base; return false }
        history.record(current:base,time:start,label:label,coalesce:0)
        return true
    }

    func finishStudioReview(_ review: StudioReview, apply: Bool) {
        guard pendingStudioReview?.id == review.id else { return }
        pendingStudioReview = nil
        let origin = chatTaskReview
        chatTaskReview = nil
        DiagLog.note("预演",apply ? "请求应用" : "取消")
        guard review.epoch == documentEpoch else { return }
        func tell(_ message: String, error: Bool = false) {
            if review.inChat { assistantNote(message) } else { showToast(message, error: error) }
        }
        guard apply else {
            tell("已取消预演，没有应用改动。")
            if review.wasPlaying && revision == review.revision { play() }
            return
        }
        let base = project
        var acceptedHistory = history
        guard let result = review.accept(current:base,time:currentTime,epoch:documentEpoch,
                                         revision:revision,history:&acceptedHistory) else {
            tell("工程已更改或实时角色引用有冲突，请重新预演。",error:true)
            return
        }
        project = result
        guard project == result else {
            project = base
            tell("实时角色引用未能保持预演内容，原工程未改动。",error:true)
            return
        }
        history = acceptedHistory
        selectedKeys = TimelineEditing.validSelection(selectedKeys, in: result)
        selectedPoint = nil
        changed()
        if let origin, origin.id == review.id {
            rememberTaskRequest(review.request,result:.edited,destination:origin.destination)
        }
        lastStudioReceipt = StudioReceipt(review,result:result,revision:revision)
        lastReport = review.report
        lastPlan = review.plan
        lastPlanStart = review.at
        let end = max(review.at, review.report.end)
        lastPlanEnd = review.plan.clearFirst || !review.inChat ? end : max(lastPlanEnd, end)
        // A timeline operation is not a transport command. In particular,
        // editing a cue must not start playback on a previously silent device.
        let quietEdit = review.plan.actions.contains {
            $0.pressureInkRequest?.swatch != nil ||
            StudioPlaneTravel.isStop($0) ||
            StudioRigHold.isHold($0) || StudioProduction.trackingWindow($0) != nil ||
            StudioPointRig(rawValue:$0.preset) != nil || StudioTimeline(rawValue:$0.preset) != nil || StudioSound(rawValue:$0.preset) != nil ||
                $0.preset == StudioDynamics.holdFrames.rawValue || $0.preset == StudioVisemeTake.id ||
                $0.preset == StudioRigGroupEdit.id || $0.preset == StudioLayerCompUpdate.id || (review.at > 600 && StudioActionEdit.isPlacementState($0))
        }
        scrub(to: quietEdit ? review.initialTime : min(review.at,result.duration))
        if let action = review.plan.actions.first, StudioRigHold.isHold(action),
           let copy = result.bones.first(where:{ $0.name == action.switchTo }) {
            selectBone(copy.id)
        }
        if review.wasPlaying || (review.inChat && !quietEdit) { play() }
        if review.inChat { suggestions = ChatPlanner.suggestions(after: review.plan.actions.map(\.preset)) }
        let mixer = review.plan.actions.contains {
            $0.preset == "audio_clip" || StudioSound(rawValue:$0.preset)?.changesMix == true
        }
        let shiftedAudio = review.plan.actions.contains { $0.preset == StudioTimeline.sequence.rawValue } &&
                           review.original.audioArrangement != result.audioArrangement
        tell(ChatPlanner.summary(for: review.report) + (mixer || shiftedAudio ? "音频编排待手动混音。" : "可一次撤销。"))
    }

    private static func chatDocument(_ rawShape: String) -> Project? {
        switch rawShape.lowercased() {
        case "blank", "": return SampleProject.blank()
        default: return nil
        }
    }

    func scheduleReplyHide() {
        let messageID = chatMessages.last?.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            guard let self, !Task.isCancelled, !self.chatBusy, self.chatMessages.last?.id == messageID else { return }
            self.showReplyCard = false
        }
    }

    func assistantNote(_ text: String) {
        chatMessages.append(ChatMessage(role: .assistant, text: text))
        showReplyCard = true
        scheduleReplyHide()
    }

    /// Native controls and chat share the same per-window, non-document operation.
    @discardableResult
    func applyPreviewCache(_ request: StudioPreviewCacheRequest, preview: Bool = false) -> String {
        guard request != .invalid else { return StudioPreviewCacheRequest.help }
        guard let frames = renderer?.previewFrames else { return "本窗口没有可用的 Metal 画布，无法缓存预览帧。" }
        if request == .inspect { return frames.report(onion:onionSkin) }
        if preview { return "预演未修改缓存。" + frames.report(onion:onionSkin) }
        let note: String
        switch request {
        case .clear:
            frames.clear()
            note = frames.limit == 0 ? "已清空。" : "已清空。继续播放会重新缓存。"
        case .limit(let count):
            guard frames.setLimit(count) else { return StudioPreviewCacheRequest.help }
            note = count == 0 ? "已关闭并清空。" : "播放画面按工程帧率取样，不改变声音或导出。"
        case .inspect, .invalid: return StudioPreviewCacheRequest.help
        }
        #if !ANIMUSE_CONTROLLER_HOST
        objectWillChange.send()
        #endif
        return note + frames.report(onion:onionSkin)
    }

    private func executeImmediateEditorCommand(_ command: ImmediateEditorCommand) -> String {
        switch command {
        case .clearCanvas:
            return clearCanvasInPlace()
        case .clearBackground:
            guard !filmAgent.isRunning, !baking, !isRecording, exportTask == nil else { return "请先结束正在运行的制作、录音或导出。" }
            if project.transparentBackground && project.backgroundGradient == nil { return "背景已经透明，角色和图层保持不变。" }
            mutate(label: "清空背景", coalesce: 0) { p in
                p.transparentBackground = true
                p.backgroundGradient = nil
            }
            return "已清空背景，角色和图层保持不变。可撤销。"
        case .clearAnimation:
            guard !filmAgent.isRunning, !baking, !isRecording, exportTask == nil else { return "请先结束正在运行的制作、录音或导出。" }
            clearAnimation()
            return "已清空动画关键帧。可撤销。"
        case .undo:
            guard !filmAgent.isRunning, !baking, !isRecording, exportTask == nil else { return "请先结束当前操作。" }
            guard history.canUndo else { return "没有可以撤销的操作。" }
            undo()
            return "已撤销上一步。"
        case .redo:
            guard !filmAgent.isRunning, !baking, !isRecording, exportTask == nil else { return "请先结束当前操作。" }
            guard history.canRedo else { return "没有可以重做的操作。" }
            redo()
            return "已重做。"
        case .play:
            guard !filmAgent.isRunning, !baking, !isRecording else { return "请先结束当前操作。" }
            play()
            return "已开始播放。"
        case .pause:
            guard !filmAgent.isRunning, !isRecording else { return "请先结束当前制作或录音。" }
            pause()
            return "已暂停播放。"
        }
    }

    func misunderstood() -> String {
        "没识别到要做的操作。想出新片，可以说「做一段 6 秒的原创动画短片：雨夜里旅人走进车站」。想要一个原创角色，可以说「做一个孙悟空角色，赛璐璐风格」。想改当前画布，可以说「让角色挥挥手」或「镜头右移 120 像素」。发「工具清单」可查看可用操作。"
    }

    /// Things the planner asks the app itself to do (files, export, undo, projects).
    func performChatEffects(_ effects: [ActionSpec], inChat: Bool = true) -> String {
        if let handoff = effects.first(where: { StudioLocalEffect.ids.contains($0.preset) || $0.preset == StudioDesk.id || $0.preset == "studio_tool" || $0.preset == "inspect_stage" || StudioSequence.kind($0) != nil || StudioSequence.isEXRImport($0) }) {
            guard effects.count == 1 else { return "请单独发起检查、导入或序列导出。" }
            return presentStudioHandoff(handoff, inChat: inChat)
        }
        var notes: [String] = []
        for e in effects {
            switch e.preset {
            case "undo":
                let had = history.canUndo
                undo()
                notes.append(had ? "已撤销上一步。" : "没有可以撤销的操作。")
            case "redo":
                let had = history.canRedo
                redo()
                notes.append(had ? "已恢复。" : "没有可以恢复的操作。")
            case "export":
                if renderQueue.isRunning {
                    notes.append("渲染队列正在运行，请稍后再导出。")
                    continue
                }
                let want = e.shape.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard let f = ExportFormat.allCases.first(where: { $0.rawValue.lowercased() == want }), !f.isSequence else {
                    notes.append("未识别导出格式。"); continue
                }
                var o = ExportOptions()
                o.format = f
                o.fps = max(1, min(FrameClock.editingRates.upperBound, project.fps))
                if f.isAnimated { o.fps = 15; o.scale = f == .gif ? 0.5 : 0.75 }
                if exportTask != nil { notes.append("已有导出任务运行中。"); continue }
                startExport(options: o)
                DiagLog.note("导出", "开始 \(f.title)")
                notes.append(f.isAnimated ? "正在生成\(f.title) 动图，完成后对话下方会出现分享按钮。" : "正在导出\(f.title)，完成后对话下方会出现分享按钮。")
            case "project":
                let op = e.text.lowercased()
                if op == "save" {
                    notes.append(saveCurrentDocument() ? "工程已保存到本机。" : "原工程未保存，请查看提示。")
                } else if op == "open" {
                    showChatProjects = true
                    notes.append("挑一个工程打开。")
                } else {
                    notes.append("未识别工程操作，未新建或替换工程。")
                }
            case "cutout":
                if !e.target.isEmpty {
                    guard let layer = TargetResolver.layer(e.target, in: project), layer.kind == .image else {
                        notes.append("未找到要去背景的图像图层。")
                        continue
                    }
                    selection = .layer(layer.id)
                }
                let before = revision
                cutoutSelected()
                notes.append(revision == before ? "未能去背景，请检查图层与主体。" : "已去掉背景。")
            case "import":
                chatImportKind = e.shape.lowercased()
                notes.append("选好素材后，可在对话里发送。")
            case "say":
                if !e.text.isEmpty { notes.append(e.text) }
            case "speak":
                guard !e.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    notes.append("没有可朗读的台词。")
                    continue
                }
                let start = e.start.isFinite ? max(0, min(600, e.start)) : 0
                speechQueue.append((text: e.text, at: start, style: (e.hint + " " + e.target + " " + e.shape).lowercased()))
                let line = e.text.count > 16 ? String(e.text.prefix(16)) + "…" : e.text
                notes.append("让它说「\(line)」。")
            case "help":
                notes.append("输入「工具清单」可查看三维镜头、多节 IK、点群变形、曝光表、液态形状、运动跟踪、面捕校准、Lua 和 Moho 交换入口。我能让角色做几十种动作、换背景、加文字道具和粒子、调镜头、改时长、改颜色大小位置，还能导出 GIF / 视频 / PSD。\n直接说想要什么就行。")
            case "again":
                if !lastPlan.actions.isEmpty {
                    guard !StudioReview.required(lastPlan, explicit: false, project: project) else {
                        notes.append("这类编辑需要先预演，请重新发送原指令。")
                        continue
                    }
                    var repeatPlan = lastPlan
                    repeatPlan.clearFirst = false
                    let repeatEdit = PreparedPlan.baked(repeatPlan, project: project, at: lastPlanEnd)
                    guard let result = repeatEdit.editedProject else {
                        notes.append(repeatEdit.failure ?? "没有可重复的动作。")
                        continue
                    }
                    guard installChatDraft(result,from:project,label:"再来一次") else {
                        notes.append("实时角色引用发生冲突，未重复编辑。"); continue
                    }
                    lastReport = repeatEdit.report
                    lastPlanStart = lastPlanEnd
                    lastPlanEnd = max(lastPlanEnd, repeatEdit.report.end)
                    changed()
                    scrub(to: lastPlanStart)
                    if !isPlaying { play() }
                    notes.append("又来了一遍。")
                } else { notes.append("还没有可以重复的动作。") }
            case "speed":
                var a = e
                a.preset = "retime"
                if a.value <= 0 { a.value = 1.5 }
                let from = e.to > e.from ? e.from : lastPlanStart
                let to = e.to > e.from ? e.to : lastPlanEnd
                if to > from {
                    a.from = from; a.to = to
                    var one = PlanSpec()
                    one.actions = [a]
                    let edit = PreparedPlan.baked(one, project: project, at: 0)
                    guard let result = edit.editedProject else { notes.append(edit.failure ?? "变速范围或倍数无效。"); continue }
                    guard installChatDraft(result,from:project,label:"变速") else {
                        notes.append("实时角色引用发生冲突，未应用变速。"); continue
                    }
                    lastPlanStart = from
                    lastPlanEnd = from + (to - from) / a.value
                    changed()
                    scrub(to: from)
                    if !isPlaying { play() }
                    notes.append(a.value < 1 ? "放慢了。" : "加快了。")
                } else { notes.append("请先添加要变速的动作。") }
            default: break
            }
        }
        if !speechQueue.isEmpty {
            let queue = speechQueue
            speechQueue = []
            let epoch = documentEpoch, previous = speechTask, ticket = UUID()
            speechTicket = ticket
            speechTask = Task { @MainActor [weak self] in
                // A finished task must release the mixer/export lock. An older
                // job finishing must never clear its queued successor.
                defer {
                    if let self, self.documentEpoch == epoch, self.speechTicket == ticket {
                        self.speechTask = nil
                    }
                }
                await previous?.value
                for item in queue {
                    guard let self, !Task.isCancelled, self.documentEpoch == epoch else { return }
                    await self.speak(item.text, at: item.at, style: item.style)
                }
            }
        }
        return notes.joined(separator: "\n")
    }

    // MARK: Settings sheet

    /// Settings pause the clip: the sheet observes the playhead, and a sheet that redraws every frame
    /// makes the controls in it less reliable under the finger.
    func openSettings() {
        wasPlayingBeforeSettings = isPlaying
        pause()
        showChatSettings = true
    }

    func resumeAfterSettings() {
        let next = pendingAfterSettings
        pendingAfterSettings = ""
        switch next {
        case "tour": showOnboarding = true
        case "log": showDiagLog = true
        case "history": showChatLog = true
        case "projects": showChatProjects = true
        default: if wasPlayingBeforeSettings { play() }
        }
    }

    // MARK: Cloud model auto-detection

    func invalidateCloudModels() {
        detectedModels = []
        cloudModelInfo = [:]
        resolvedCloudModel = ""
        cloudStatus = ""
        lastCloudProbeAt = nil
    }

    /// Asks the endpoint for its model list (trying both protocols when the choice is "auto").
    @discardableResult
    func detectCloudModels() async -> Bool {
        guard !detecting, !Task.isCancelled else { return false }
        guard !cloudAPIKey.isEmpty, !cloudBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            cloudStatus = "先填写地址和 API Key。"
            return false
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastCloudProbeAt, now - last < 3 { return !detectedModels.isEmpty }
        lastCloudProbeAt = now
        detecting = true
        defer { detecting = false }
        let matches = settingsCheck()
        let primary = CloudProvider.resolved(cloudProvider, baseURL: cloudBaseURL)
        let attempts: [CloudProvider] = cloudProvider == .auto ? [primary, primary == .openAI ? .anthropic : .openAI] : [cloudProvider]
        var failures: [String] = []
        for candidate in attempts {
            guard matches(), !Task.isCancelled else { return false }
            let id = String(UUID().uuidString.prefix(8))
            guard let req = CloudWire.modelsRequest(provider: candidate, baseURL: cloudBaseURL, apiKey: cloudAPIKey) else {
                failures.append("\(candidate.rawValue)：地址无效")
                DiagLog.error("云端·探测", "\(id) · \(candidate.rawValue) · 地址无效（需要完整 HTTP(S) API 地址）")
                continue
            }
            let started = ProcessInfo.processInfo.systemUptime
            func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - started) * 1000) }
            DiagLog.note("云端·探测", "\(id) GET · \(candidate.rawValue) · \(CloudWire.endpointDiagnostic(req.url))")
            let data: Data, response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for:req,delegate:CloudWire.NoRedirect())
            } catch {
                guard matches(), !Task.isCancelled, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return false }
                let reason = CloudWire.errorDiagnostic(error)
                failures.append("\(candidate.rawValue)：\(reason)")
                DiagLog.error("云端·探测", "\(id) +\(elapsed())ms · \(reason)")
                continue
            }
            guard matches(), !Task.isCancelled else { return false }
            let detail = CloudWire.responseDiagnostic(response, data: data)
            guard let http = response as? HTTPURLResponse else {
                failures.append("\(candidate.rawValue)：非 HTTP 响应")
                DiagLog.error("云端·探测", "\(id) +\(elapsed())ms · \(detail)")
                continue
            }
            if let status = CloudWire.embeddedStatus(data) {
                // A rejected key can arrive as HTTP 200 with an error object (CloudWire.embeddedStatus).
                let hint = CloudWire.statusHint(status)
                failures.append("\(candidate.rawValue)：服务拒绝了这次请求 · \(hint)")
                DiagLog.error("云端·探测", "\(id) +\(elapsed())ms · \(detail) · \(hint)")
                continue
            }
            guard (200..<300).contains(http.statusCode) else {
                let hint = CloudWire.statusHint(http.statusCode)
                failures.append("\(candidate.rawValue)：HTTP \(http.statusCode) · \(hint)")
                DiagLog.error("云端·探测", "\(id) +\(elapsed())ms · \(detail) · \(hint)")
                continue
            }
            let models = CloudWire.parseModels(data: data)
            if models.isEmpty {
                failures.append("\(candidate.rawValue)：HTTP \(http.statusCode)，列表为空或格式不兼容")
                DiagLog.error("云端·探测", "\(id) +\(elapsed())ms · \(detail) · 无有效模型 ID")
                continue
            }
            DiagLog.note("云端·探测", "\(id) +\(elapsed())ms · \(detail) · \(models.count) 个模型")
            // Preserve Auto when the default protocol works. A provider change invalidates the old cache.
            if cloudProvider == .auto && candidate != primary { cloudProvider = candidate }
            detectedModels = models
            cloudModelInfo = candidate == .anthropic ? CloudWire.listedModelInfo(data) : [:]
            cloudStatus = "找到 \(models.count) 个模型"
            if cloudModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                cloudStatus += CloudWire.pickModel(models).map { "，自动选用 \($0)" } ?? "，请手动选择对话模型。"
            }
            DiagLog.note("云端", "\(candidate.rawValue): 找到 \(models.count) 个模型")
            savePlannerSettings()
            return true
        }
        guard matches(), !Task.isCancelled else { return false }
        cloudStatus = "模型探测失败：" + failures.joined(separator: "；") + "。若服务不提供模型列表，可手填模型名；探测成功也不代表模型可调用。"
        DiagLog.error("云端·探测", cloudStatus)
        return false
    }

    func ensureCloudModel() async -> String? {
        let manual = cloudModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !manual.isEmpty { return manual }
        if detectedModels.isEmpty {
            guard await detectCloudModels() else { return nil }
        }
        return CloudWire.pickModel(detectedModels)
    }

    // MARK: Imports started from chat

    func chatImportedImage(_ image: UIImage) {
        let before = project.bones.count
        addImageLayer(image: image, name: "image")
        autoRigImage()
        assistantNote(project.bones.count > before
                      ? "图片加进来了，肢体也认出来了、骨骼绑好了。告诉我怎么让它动。"
                      : "图片加进来了。告诉我怎么用它。")
        fitView()
    }

    func chatImportedFile(kind: String, url: URL) {
        switch kind {
        case "psd": importPSD(from: url)
        case "video": importVideoFrames(from: url, everyNth: 2, maxFrames: 90)
        case "sequence": importSequence(urls: [url], hold: 2)
        case "svg": importSVG(from: url)
        case "svg-sample": importSampleSVG()
        case "audio": Task { await importAudio(from: url, lipsync: true) }
        default: importPSD(from: url)
        }
        assistantNote("收到，正在处理。告诉我接下来要它做什么。")
    }
}
