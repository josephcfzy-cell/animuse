import SwiftUI
import UniformTypeIdentifiers

/// One line of the conversation shown under the canvas.
struct ChatMessage: Identifiable, Hashable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var text: String
}

// MARK: - Chat-first operation: the user describes, the app does.

extension AppModel {
    /// Which brain answers: the chosen one, falling back to what actually works on this device.
    var effectivePlannerKind: PlannerKind {
        if plannerKind == .onDevice { return OnDevicePlannerSupport.available ? .onDevice : (cloudAPIKey.isEmpty ? .builtin : .cloud) }
        if plannerKind == .cloud { return cloudAPIKey.isEmpty ? .builtin : .cloud }
        return .builtin
    }

    func chatPlanner(_ kind: PlannerKind) -> any Planner {
        switch kind {
        case .onDevice: return makeOnDevicePlanner() ?? BuiltInPlannerService()
        case .cloud:
            return CloudPlanner(baseURL: cloudBaseURL, apiKey: cloudAPIKey,
                                model: resolvedCloudModel.isEmpty ? cloudModel : resolvedCloudModel, provider: cloudProvider)
        case .builtin: return BuiltInPlannerService()
        }
    }

    /// Turns one request into actions, applies them, and answers. Everything the app can do goes through here.
    func sendChat(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !chatBusy else { return }
        keyboardDismissRequest += 1   // the answer is watched, not typed
        chatDraft = ""
        chatMessages.append(ChatMessage(role: .user, text: text))
        if chatMessages.count > 60 { chatMessages.removeFirst(chatMessages.count - 60) }
        chatBusy = true
        showReplyCard = false
        defer { chatBusy = false }

        var kind = effectivePlannerKind
        if kind == .cloud {
            // With no model name saved, ask the endpoint which models exist and pick one.
            resolvedCloudModel = await ensureCloudModel() ?? ""
            if resolvedCloudModel.isEmpty { kind = .builtin }
        }
        DiagLog.note("请求", "「\(text)」 · 大脑=\(kind.rawValue)")
        let lower = text.lowercased()
        // "然后 / 接着 / 再" appends after the last block; anything else edits the current block.
        let sequential = ["然后", "接着", "再", "之后", "随后", "最后", "说完", "做完", "then", "after that"].contains { lower.contains($0) }
        let blockStart = sequential ? lastPlanEnd : lastPlanStart
        var feedback: [String] = []
        var reply = ""
        var effects: [ActionSpec] = []
        var used: [String] = []
        var end = blockStart
        var recorded = false
        var failed = false
        var applied = PlanSpec()

        for pass in 0..<3 {
            var context = PlannerContext(project: project)
            context.scene = SceneSummary.describe(project)
            context.feedback = feedback
            let plan: PlanSpec
            do {
                plan = try await chatPlanner(kind).plan(prompt: text, context: context)
            } catch {
                DiagLog.error("AI", "\(kind.rawValue): \(error.localizedDescription)" + (kind != .builtin ? " → 改用内置指令" : ""))
                if kind != .builtin { kind = .builtin; feedback = []; continue }
                reply = "没连上 AI（\(error.localizedDescription)）。可以在设置里换成「内置指令」或「端侧」模式。"
                break
            }
            if !plan.reply.isEmpty { reply = plan.reply }
            DiagLog.note("AI", "\(kind.rawValue) 计划: " + Self.describe(plan))
            var scene = PlanSpec()
            scene.title = plan.title
            scene.clearFirst = plan.clearFirst || lower.contains("从头") || lower.contains("重新做")
            for a in plan.actions {
                if ActionApplier.appPresets.contains(a.preset) { effects.append(a) } else { scene.actions.append(a) }
            }
            used += plan.actions.map { $0.preset }
            if !scene.actions.isEmpty {
                if !recorded { history.record(current: project, time: currentTime, label: text); recorded = true }
                let at = scene.clearFirst ? 0 : blockStart
                let report = ActionApplier.apply(scene, to: &project, at: at)
                lastReport = report
                applied = scene
                lastPlan = scene
                failed = report.items.contains { !$0.isOK }
                feedback = report.items.map { $0.isOK ? "\($0.action.preset): ok" : "\($0.action.preset): \($0.status)" }
                DiagLog.note("执行", report.items.map { "\($0.action.preset): \($0.status)" }.joined(separator: " · "))
                for item in report.items where item.isOK { end = max(end, item.endTime) }
            } else if effects.isEmpty && feedback.isEmpty {
                if kind == .builtin || pass == 2 {
                    if reply.isEmpty { reply = misunderstood() }
                    break
                }
                feedback = ["nothing matched: the request needs chat-level presets (export, project, import, undo, clip, transform, recolor) or a motion preset"]
                continue
            }
            // A model that got something wrong gets one chance to correct the names it used.
            if kind == .builtin || !failed || pass == 2 { break }
            feedback.append("Fix the failed actions (use the exact bone and layer names from the scene) and answer again with the complete list.")
        }

        let notes = await performChatEffects(effects)
        if reply.isEmpty { reply = recorded ? ChatPlanner.summary(for: lastReport ?? ApplyReport()) : "" }
        if !notes.isEmpty { reply = reply.isEmpty ? notes : reply + "\n" + notes }
        if reply.isEmpty { reply = "好的。" }
        if recorded {
            changed()
            if applied.clearFirst {
                lastPlanStart = 0
                lastPlanEnd = max(0, end)
            } else if sequential {
                lastPlanStart = blockStart
                lastPlanEnd = max(blockStart, end)
            } else {
                lastPlanEnd = max(lastPlanEnd, end)
            }
            scrub(to: min(applied.clearFirst ? 0 : blockStart, project.duration))
            if !isPlaying { play() }
        }
        DiagLog.note("回复", reply.replacingOccurrences(of: "\n", with: " / "))
        chatMessages.append(ChatMessage(role: .assistant, text: reply))
        showReplyCard = true
        let next = ChatPlanner.suggestions(after: used)
        if !next.isEmpty { suggestions = next }
        scheduleReplyHide()
    }

    func scheduleReplyHide() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            guard let self, !self.chatBusy else { return }
            self.showReplyCard = false
        }
    }

    func assistantNote(_ text: String) {
        chatMessages.append(ChatMessage(role: .assistant, text: text))
        showReplyCard = true
        scheduleReplyHide()
    }

    func misunderstood() -> String {
        "这句我还没学会。可以这样说：让角色挥挥手 / 跳个舞 / 走路 / 笑一下 / 换成夜空背景 / 下雪 / 加个标题「你好」/ 时长改成 8 秒 / 导出 GIF / 保存。\n（在设置里连上 AI 模型后，怎么说都行）"
    }

    /// Things the planner asks the app itself to do (files, export, undo, projects).
    func performChatEffects(_ effects: [ActionSpec]) async -> String {
        var notes: [String] = []
        for e in effects {
            switch e.preset {
            case "undo":
                let had = history.canUndo
                undo()
                if had { notes.append("已撤销上一步。") }
            case "redo":
                let had = history.canRedo
                redo()
                if had { notes.append("已恢复。") }
            case "export":
                let want = e.shape.lowercased()
                let f: ExportFormat = want == "png" ? .pngSequence : (ExportFormat.allCases.first { $0.rawValue == want } ?? .mp4)
                var o = ExportOptions()
                o.format = f
                if f.isAnimated { o.fps = 15; o.scale = f == .gif ? 0.5 : 0.75 }
                if exportTask != nil { exportTask?.cancel(); exportTask = nil }
                startExport(options: o)
                DiagLog.note("导出", "开始 \(f.title)")
                notes.append(f.isAnimated ? "正在生成\(f.title) 动图，好了点右上角的分享。" : "正在导出\(f.title)，好了点右上角的分享。")
            case "project":
                let op = e.text.lowercased()
                if op == "save" {
                    saveCurrentDocument()
                    DiagLog.note("工程", "已保存 \(documentName)")
                    notes.append("工程已保存。")
                } else if op == "open" {
                    showChatProjects = true
                    notes.append("挑一个工程打开。")
                } else {
                    let shape = e.shape.lowercased()
                    pause()
                    if SceneTemplates.all().contains(where: { $0.id == shape }) { newDocumentFromTemplate(shape) }
                    else { newDocument(["cat", "robot", "blank", "blob"].contains(shape) ? shape : "blob") }
                    lastPlanStart = 0; lastPlanEnd = 0
                    fitView()
                    play()
                    DiagLog.note("工程", "新建 \(shape)")
                    notes.append("新建好了，告诉我角色要做什么。")
                }
            case "import":
                chatImportKind = e.shape.lowercased()
                notes.append("选一个文件，我来处理。")
            case "say":
                if !e.text.isEmpty { notes.append(e.text) }
            case "speak":
                speechQueue.append((text: e.text, at: e.start, style: (e.hint + " " + e.target + " " + e.shape).lowercased()))
                let line = e.text.count > 16 ? String(e.text.prefix(16)) + "…" : e.text
                notes.append("让它说「\(line)」。")
            case "help":
                notes.append("我能让角色做几十种动作、换背景、加文字道具和粒子、调镜头、改时长、改颜色大小位置，还能导出 GIF / 视频 / PSD。\n直接说想要什么就行。")
            case "again":
                if !lastPlan.actions.isEmpty {
                    history.record(current: project, time: currentTime, label: "再来一次")
                    let rep = ActionApplier.apply(lastPlan, to: &project, at: lastPlanEnd)
                    lastPlanStart = lastPlanEnd
                    lastPlanEnd = max(lastPlanEnd, rep.end)
                    changed()
                    scrub(to: lastPlanStart)
                    if !isPlaying { play() }
                    notes.append("又来了一遍。")
                }
            case "speed":
                var a = e
                if a.value <= 0 { a.value = 1.5 }
                let from = lastPlanStart, to = max(lastPlanStart + 0.1, lastPlanEnd)
                if to > from + 0.05 {
                    history.record(current: project, time: currentTime, label: "变速")
                    a.from = from; a.to = to
                    var one = PlanSpec()
                    one.actions = [a]
                    _ = ActionApplier.apply(one, to: &project, at: 0)
                    lastPlanEnd = from + (to - from) / a.value
                    changed()
                    scrub(to: from)
                    if !isPlaying { play() }
                    notes.append(a.value < 1 ? "放慢了。" : "加快了。")
                }
            default: break
            }
        }
        if !speechQueue.isEmpty {
            let queue = speechQueue
            speechQueue = []
            Task { for item in queue { await speak(item.text, at: item.at, style: item.style) } }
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
        // A full-screen editor presented while the sheet is still closing is dismissed with it: wait for it.
        let next = pendingAfterSettings
        pendingAfterSettings = ""
        switch next {
        case "advanced":
            // The sheet is still being torn down inside this callback: an editor shown now is dismissed with it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showAdvanced = true }
        case "tour": showOnboarding = true
        case "log": showDiagLog = true
        default: if wasPlayingBeforeSettings { play() }
        }
    }

    // MARK: Cloud model auto-detection

    /// Asks the endpoint for its model list (trying both protocols when the choice is "auto").
    @discardableResult
    func detectCloudModels() async -> Bool {
        guard !detecting else { return false }
        guard !cloudAPIKey.isEmpty, !cloudBaseURL.trimmingCharacters(in: .whitespaces).isEmpty else {
            cloudStatus = "先填写地址和 API Key。"
            return false
        }
        detecting = true
        defer { detecting = false }
        let attempts: [CloudProvider] = cloudProvider == .auto ? [.openAI, .anthropic] : [cloudProvider]
        for candidate in attempts {
            guard let req = CloudWire.modelsRequest(provider: candidate, baseURL: cloudBaseURL, apiKey: cloudAPIKey) else { continue }
            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { continue }
            let models = CloudWire.parseModels(data: data)
            if models.isEmpty { continue }
            detectedModels = models
            if cloudProvider == .auto { cloudProvider = candidate }
            cloudStatus = "找到 \(models.count) 个模型" + (cloudModel.isEmpty ? "，自动选用 \(CloudWire.pickModel(models) ?? "")" : "")
            DiagLog.note("云端", "\(candidate.rawValue): 找到 \(models.count) 个模型" + (cloudModel.isEmpty ? " · 自动选用 \(CloudWire.pickModel(models) ?? "")" : ""))
            savePlannerSettings()
            return true
        }
        cloudStatus = "没探测到模型：检查地址和 Key，或直接手填模型名。"
        DiagLog.note("云端", "没探测到模型 · \(attempts.map { $0.rawValue }.joined(separator: "/")) · \(cloudBaseURL)")
        return false
    }

    func ensureCloudModel() async -> String? {
        if !cloudModel.trimmingCharacters(in: .whitespaces).isEmpty { return cloudModel }
        if detectedModels.isEmpty { await detectCloudModels() }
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
