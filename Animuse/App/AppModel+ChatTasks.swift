import Foundation

extension AppModel {
    /// Never infer eligibility from a transcript. These paths are used only at
    /// the successful generative planning and validated film boundaries.
    func taskDestination(_ kind: PlannerKind) -> ChatTaskDestination? {
        guard previewScenario == nil else { return nil }
        switch kind {
        case .builtin: return nil
        case .onDevice: return .device
        case .cloud:
            guard !cloudAPIKey.isEmpty, let url = URLComponents(string:cloudBaseURL),
                  url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
                  url.host?.isEmpty == false, url.scheme?.lowercased() == "https" else { return nil }
            return .cloud(chatCloudScope)
        }
    }

    func taskReference(_ destination: ChatTaskDestination?) -> String {
        guard let destination else { return "" }
        return chatBook.active.reference(for:destination,keys:[cloudAPIKey,miMoAPIKey])
    }

    func rememberTaskRequest(_ prompt: String, result: ChatTaskReference.Outcome,
                             destination: ChatTaskDestination?) {
        guard let destination, !FilmAgentStory.requiresOffline(prompt),
              !FilmAgentStory.hasVoiceRequest(prompt) else { return }
        chatBook.active.remember(prompt,result:result,destination:destination,keys:[cloudAPIKey,miMoAPIKey])
        chatTaskDidChange()
    }
}

// MARK: - Document-local conversation controller

extension AppModel {
    var chatSessions: [ChatTaskSummary] {
        chatBook.tasks.map(\.summary).sorted { $0.updatedAt > $1.updatedAt }
    }

    var chatSessionLimit: Int { ChatTaskBook.limit }
    var activeChatSessionID: UUID { chatBook.activeID }
    var activeChatSessionTitle: String { chatBook.active.title }

    var canChangeChatSession: Bool {
        !chatBusy && !isPlanning && !filmAgent.isRunning && !filmAgent.hasDrawingHold &&
        filmAgentTask == nil && !filmInstallationInProgress && pendingStudioReview == nil &&
        pendingStudioHandoff == nil && chatDirector == nil && editorDirector == nil &&
        chatImportKind.isEmpty && speechTask == nil && !isRecording && !baking &&
        !inputActive && !renderQueue.isRunning && exportTask == nil && pictureRunID == nil
    }

    /// Debounce typing, then save immediately on completion, backgrounding,
    /// document changes and task actions. Never encode a catalog per keystroke.
    func chatTaskDidChange() {
        guard !restoringChatTask, previewScenario == nil else { return }
        chatTaskDirty = true
        chatTaskSaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in _ = self?.flushChatTask() }
        chatTaskSaveWork = work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.65,execute:work)
    }

    private func snapshotOfChatTask() throws -> ChatTaskRecord {
        let keys = [cloudAPIKey,miMoAPIKey]
        guard chatDraft.utf8.count <= 64*1024 else { throw ChatTaskStore.Issue.draft }
        guard !ChatTaskPrivacy.sensitive(chatDraft,keys:keys) else { throw ChatTaskStore.Issue.sensitive }
        var item = chatBook.active
        item.draft = chatDraft
        item.start = max(0,lastPlanStart)
        item.end = max(item.start,lastPlanEnd)
        item.updatedAt = Date()
        item.messages = chatMessages.suffix(60).map { line in
            var safe = line
            if line.text.utf8.count > 32*1024 || ChatTaskPrivacy.sensitive(line.text,keys:keys) {
                safe.text = "（敏感或超长内容未存档）"
            }
            return safe
        }
        if item.title == "新任务", let first = item.messages.first(where:{ $0.role == .user }) {
            let text = first.text.split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
            if !text.isEmpty { item.title = String(text.prefix(24)) }
        }
        return item
    }

    @discardableResult
    func flushChatTask() -> Bool {
        chatTaskSaveWork?.cancel()
        chatTaskSaveWork = nil
        guard chatTaskDirty, !restoringChatTask, previewScenario == nil else { return true }
        do {
            var next = chatBook
            next.active = try snapshotOfChatTask()
            return persistChatBook(next)
        } catch {
            showToast(error.localizedDescription,error:true)
            return false
        }
    }

    /// One atomic transaction for the message log, active selection and the
    /// separate eligible memory cards. No in-memory switch on a failed write.
    private func persistChatBook(_ candidate: ChatTaskBook) -> Bool {
        do {
            if let id = docID, chatBookUnavailable {
                try candidate.validate()
                windowChatBooks[id] = (candidate,savedChatBook)
                chatBook = candidate
                chatTaskDirty = false
                showToast("本机记录无法读取，临时任务仅保留在当前窗口。",error:true)
                return true
            }
            var next = candidate
            if let id = docID, previewScenario == nil {
                let saved = try chatTaskStore.save(next,document:id,previous:savedChatBook)
                next = saved.book
                savedChatBook = next
                windowChatBooks[id] = nil
                if saved.forked { showToast("其他窗口也编辑了此任务，已保留两个版本。") }
            }
            let changedElsewhere = next.activeID == activeChatSessionID && next.active != candidate.active
            chatBook = next
            chatTaskDirty = false
            if changedElsewhere { restoreActiveTask() }
            return true
        } catch {
            showToast("任务记录未保存：" + error.localizedDescription,error:true)
            return false
        }
    }

    /// Document saves and navigation must remain available if an unsaved
    /// draft is sensitive or oversized, or a task file becomes unavailable.
    /// Never copy this recovery snapshot to disk or to a new film document.
    func parkChatForDocumentChange() {
        guard !flushChatTask(), let id = docID, previewScenario == nil else { return }
        var temporary = chatBook
        temporary.active.messages = Array(chatMessages.suffix(60))
        temporary.active.draft = chatDraft
        windowChatBooks[id] = (temporary,savedChatBook)
    }

    private func restoreActiveTask(keepingFilm: Bool = false) {
        chatTaskSaveWork?.cancel()
        chatTaskSaveWork = nil
        chatTaskDirty = false
        restoringChatTask = true
        defer { restoringChatTask = false }
        let selected = chatBook.active
        chatMessages = selected.messages
        chatDraft = selected.draft
        keyboardDismissRequest += 1
        suggestions = ChatPlanner.initialSuggestions
        showReplyCard = selected.messages.last?.role == .assistant
        if showReplyCard { scheduleReplyHide() }
        if !keepingFilm { filmAgent = FilmAgentState() }
        chatTaskReview = nil
        lastStudioReceipt = nil
        lastPictureResult = nil
        pictureRunID = nil
        lastReport = nil
        let anchor = chatTaskPlans[selected.id]
        lastPlan = anchor?.revision == revision ? (anchor?.plan ?? PlanSpec()) : PlanSpec()
        lastPlanStart = min(selected.start,project.duration)
        lastPlanEnd = min(selected.end,project.duration)
    }

    func activateChatTasks(carrying request: ChatTaskRecord? = nil) {
        chatTaskPlans.removeAll()
        savedChatBook = nil
        chatBookUnavailable = false
        if let id = docID, previewScenario == nil {
            do { savedChatBook = try chatTaskStore.load(id) }
            catch {
                chatBookUnavailable = true
                showToast("本机任务记录无法打开，原文件未改动。",error:true)
            }
        }
        if let id = docID, let parked = windowChatBooks[id] {
            // Keep the original optimistic baseline. Another window may have
            // edited or deleted a sibling while this draft was parked.
            savedChatBook = parked.original
            chatBook = parked.book
            restoreActiveTask()
            if !chatBookUnavailable { chatTaskDidChange() }
        } else if var request, savedChatBook == nil {
            // Only a committed chat-generated project can cross this boundary.
            // Carry this task only, not pending approvals or old canvas anchors.
            request.start = 0
            request.end = 0
            chatBook = ChatTaskBook(request)
            restoreActiveTask(keepingFilm:filmAgent.isRunning)
            chatTaskDidChange()
            flushChatTask()
        } else {
            chatBook = savedChatBook ?? ChatTaskBook()
            restoreActiveTask()
        }
    }

    /// A rename migrates the local catalog; a project conflict keeps the
    /// original sibling window's catalog intact, and snapshots our own.
    func rebindChatTasks(from old: String, removeOriginal: Bool) {
        guard let id = docID, id != old, previewScenario == nil else { return }
        if let parked = windowChatBooks[old] {
            windowChatBooks[id] = parked
            if removeOriginal { windowChatBooks[old] = nil }
        }
        guard !chatBookUnavailable else { return }
        do {
            var copy = removeOriginal ? try chatTaskStore.load(old) ?? chatBook : chatBook
            if copy.tasks.contains(where:{ $0.id == activeChatSessionID }) {
                copy.activeID = activeChatSessionID
            } else { throw ChatTaskStore.Issue.conflict }
            guard try chatTaskStore.load(id) == nil else { throw ChatTaskStore.Issue.conflict }
            savedChatBook = nil
            let parked = windowChatBooks[id]
            guard persistChatBook(copy) else { chatTaskDidChange(); return }
            if let parked {
                windowChatBooks[id] = parked
                savedChatBook = parked.original
                chatBook = parked.book
                chatTaskDidChange()
            }
            if removeOriginal { try chatTaskStore.delete(old) }
        } catch {
            showToast("原任务记录迁移失败：" + error.localizedDescription,error:true)
        }
    }

    func removeChatTasks(_ id: String) {
        guard previewScenario == nil else { return }
        windowChatBooks[id] = nil
        do { try chatTaskStore.delete(id) }
        catch { showToast("工程已删除，本机任务记录清理失败。",error:true) }
    }

    private func switchTask(_ next: ChatTaskBook) -> Bool {
        let previousID = activeChatSessionID
        guard persistChatBook(next) else { return false }
        if chatBook.tasks.contains(where:{ $0.id == previousID }), previousID != activeChatSessionID {
            // Keep replay available only in the same window and on the same
            // revision. Raw executable plans must never enter the archive.
            chatTaskPlans[previousID] = (revision,lastPlan)
        }
        restoreActiveTask()
        return true
    }

    @discardableResult
    func newChatSession() -> Bool {
        guard canChangeChatSession, flushChatTask() else { return false }
        guard chatBook.tasks.count < chatSessionLimit else {
            showToast(ChatTaskStore.Issue.capacity.localizedDescription,error:true)
            return false
        }
        var next = chatBook
        let task = ChatTaskRecord()
        next.tasks.append(task)
        next.activeID = task.id
        return switchTask(next)
    }

    @discardableResult
    func selectChatSession(_ id: UUID) -> Bool {
        guard canChangeChatSession, flushChatTask(), chatBook.tasks.contains(where:{ $0.id == id }) else { return false }
        guard activeChatSessionID != id else { return true }
        var next = chatBook
        next.activeID = id
        return switchTask(next)
    }

    @discardableResult
    func renameChatSession(_ id: UUID, title: String) -> Bool {
        guard canChangeChatSession, flushChatTask(),
              let index = chatBook.tasks.firstIndex(where:{ $0.id == id }) else { return false }
        let name = String(title.split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ").prefix(48))
        guard !name.isEmpty, !ChatTaskPrivacy.sensitive(name,keys:[cloudAPIKey,miMoAPIKey]) else {
            showToast("请输入不含密钥的任务名称。",error:true)
            return false
        }
        var next = chatBook
        next.tasks[index].title = name
        next.tasks[index].updatedAt = Date()
        return persistChatBook(next)
    }

    @discardableResult
    func clearCurrentChatSession() -> Bool {
        guard canChangeChatSession else { return false }
        var next = chatBook
        next.active = ChatTaskRecord(id:activeChatSessionID)
        guard persistChatBook(next) else { return false }
        chatTaskPlans[activeChatSessionID] = nil
        restoreActiveTask()
        return true
    }

    @discardableResult
    func deleteChatSession(_ id: UUID) -> Bool {
        guard canChangeChatSession, id == activeChatSessionID || flushChatTask(),
              chatBook.tasks.contains(where:{ $0.id == id }) else { return false }
        var next = chatBook
        next.tasks.removeAll { $0.id == id }
        if next.tasks.isEmpty { next = ChatTaskBook() }
        else if id == activeChatSessionID, let replacement = next.tasks.max(by:{ $0.updatedAt < $1.updatedAt }) {
            next.activeID = replacement.id
        }
        let wasActive = id == activeChatSessionID
        guard persistChatBook(next) else { return false }
        chatTaskPlans[id] = nil
        if wasActive { restoreActiveTask() }
        return true
    }
}
