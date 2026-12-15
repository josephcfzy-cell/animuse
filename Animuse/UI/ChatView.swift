import SwiftUI
import AVKit

/// The conversation remains mounted when a tool is requested. There is one
/// editing surface, one submit path, and one presenter for every review.
struct ChatView: View {
    @EnvironmentObject var vm: AppModel
    @StateObject private var voice = VoiceInput()
    @AppStorage(PhoneLiveConfig.storageKey) private var phoneConfig = Data()
    @StateObject private var attachments = ChatAttachmentDraft()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var resumeVoicePlayback: UUID?
    @State private var resumeProjectPlayback: UUID?
    @State private var packRequestEpoch: UUID?
    @State private var showShortFilm = false
    @State private var resumeFilmPlayback: UUID?
    @State private var showDirectory = false
    @State private var showTasks = false
    @State private var receiptVisible = true
    @State private var movie: AgentMovie?
    @State private var resumeMoviePlayback: UUID?
    @State private var submitting = false
    @State private var submission: Task<Void, Never>?
    @FocusState private var inputFocused: Bool

    private var sending: Bool {
        vm.chatBusy || vm.isPlanning || vm.filmAgent.isRunning || attachments.isBusy
    }

    private var canSubmit: Bool {
        !sending && !vm.isRecording && !vm.inputActive && !attachments.isPresenting &&
            vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil
    }

    // The model also guards its mutations. Keep these window-local checks
    // beside the submission lock, not in a snapshot taken when a sheet opens.
    private var canBrowseTasks: Bool {
        scenePhase == .active && !submitting && canSubmit && vm.chatImportKind.isEmpty &&
            attachments.pendingSoundConsent == nil &&
            !voice.isPreparing && !voice.isListening && !voice.isFinishing
    }

    private var taskChangeBlock: String? {
        guard canBrowseTasks else { return "请先完成当前操作。" }
        if vm.filmAgent.hasDrawingHold { return "有未完成的续画，请先返回继续，或放弃续画进度。" }
        if !attachments.isEmpty { return "请先发送或移除当前任务的附件。" }
        if !vm.canChangeChatSession { return "请先完成或取消当前操作。" }
        return nil
    }

    @discardableResult
    private func startTask() -> Bool {
        guard taskChangeBlock == nil else { return false }
        inputFocused = false
        let previous = vm.toast
        guard vm.newChatSession() else {
            // At the limit, show the task list so the user can choose what to keep.
            if vm.chatSessions.count >= vm.chatSessionLimit { showTasks = true }
            return false
        }
        // Two empty tasks look the same. Acknowledge creation without
        // hiding a conflict warning emitted by the storage layer.
        if vm.toast == previous {
            vm.showToast(vm.chatBookUnavailable ? "已新建临时任务，仅保留在当前窗口。" : "已新建任务，画布保持不变。")
        }
        return true
    }

    private var workspaceAccent: Color {
        guard let config = try? PhoneLiveConfig.decode(phoneConfig),
              let hex = config.accentHex else { return Theme.accent }
        return Theme.monochromeAccent(hex)
    }

    // Keep the large SwiftUI modifier chain in separately type-checked views.
    private var workspaceLayout: some View {
        GeometryReader { window in
            VStack(spacing: 0) {
                workspaceMain
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar(height: window.size.height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .tint(workspaceAccent)
        .background(Theme.workspaceBackdrop.ignoresSafeArea())
    }

    // Keep the original renderer mounted while reading or replying in chat.
    // Both modes use the same composer, task, draft, attachments and submit lock.
    private var workspaceMain: some View {
        ZStack {
            ContentView(typing: inputFocused, locked: sending, dismissKeyboard: { inputFocused = false }) {
                chatActions
            }
            .opacity(vm.showChatLog ? 0 : 1)
            .allowsHitTesting(!vm.showChatLog)
            .accessibilityHidden(vm.showChatLog)
            if vm.showChatLog {
                ExpandedChatTranscript(block: { taskChangeBlock }, close: {
                    inputFocused = false
                    vm.showChatLog = false
                }, tasks: {
                    inputFocused = false
                    showTasks = true
                }, newTask: { _ = startTask() })
                .environmentObject(vm)
            }
        }
    }

    private var workspaceLifecycle: some View {
        workspaceLayout
        .onAppear {
            vm.logLaunchOnce()
            if !vm.isPlaying && !vm.filmAgent.isRunning && !ProcessInfo.processInfo.arguments.contains("-ui-test-paused") {
                vm.play()
            }
            // The optional tour is available in Settings; first launch goes directly to the canvas.
        }
        .onChange(of: vm.keyboardDismissRequest) { _, _ in inputFocused = false }
        .onChange(of: vm.activeChatSessionID) { _, _ in
            inputFocused = false
            cancelVoice()
            attachments.reset()
        }
        .onChange(of: vm.documentEpoch) { _, _ in
            showTasks = false
            vm.showChatLog = false
            cancelVoice()
            attachments.reset()
            movie = nil
            resumeMoviePlayback = nil
            receiptVisible = vm.filmAgent.isRunning
        }
    }

    private var workspaceFilmEvents: some View {
        workspaceLifecycle
        .onChange(of: vm.filmAgent.isRunning) { _, running in
            if running {
                inputFocused = false
                cancelVoice()
                vm.showsToolDrawer = false
            }
            receiptVisible = true
        }
        .onChange(of: vm.filmAgent.failure) { _, failure in
            if failure != nil { receiptVisible = true }
        }
        .onChange(of: vm.filmAgent.outputURL) { _, output in
            if output != nil { receiptVisible = true }
        }
    }

    private var workspace: some View {
        workspaceFilmEvents
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                cancelVoice()
                if vm.filmAgent.isRunning { vm.cancelFilmAgent(.background) }
                else { cancelSubmission() }
            }
        }
        .onChange(of: voiceObscured) { _, obscured in if obscured { cancelVoice() } }
        .onChange(of: inputFocused) { _, focused in if focused { voice.cancel() } }
        .onChange(of: voice.isPreparing || voice.isListening) { _, busy in if !busy { resumeVoiceIfNeeded() } }
        .onDisappear { cancelVoice(); cancelSubmission() }
        .alert("语音输入", isPresented: Binding(get: { voice.errorMessage != nil },
                                              set: { if !$0 { voice.clearError() } })) {
            Button("好", role: .cancel) { voice.clearError() }
        } message: { Text(voice.errorMessage ?? "") }
    }

    private var presentationHost: some View {
        workspace
            .task { await vm.runPreviewIfRequested() }
            .sheet(isPresented: $vm.showOnboarding, onDismiss: { vm.onboardingSeen = true }) {
                OnboardingSheet { vm.onboardingSeen = true }.environmentObject(vm)
            }
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-debug-dump") else { return }
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                vm.debugDump()
            }
            .modifier(StudioReviewPresenter())
            .sheet(isPresented: $vm.showChatSettings, onDismiss: settingsClosed) { ChatSettingsSheet().environmentObject(vm) }
            .sheet(isPresented: $vm.showChatProjects, onDismiss: projectsClosed) {
                DocumentSheet { packRequestEpoch = vm.documentEpoch }.environmentObject(vm)
            }
            .sheet(item:$vm.chatDirector) { DirectorSheet(request:$0).environmentObject(vm) }
            .sheet(isPresented: $vm.showDiagLog) { DiagLogSheet().environmentObject(vm) }
    }

    var body: some View {
        presentationHost
            .sheet(isPresented: $showTasks) {
                ChatTaskSheet(block: { taskChangeBlock }, canDiscard: { canBrowseTasks }, create: startTask)
                    .environmentObject(vm)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showShortFilm, onDismiss: shortFilmClosed) {
                ShortFilmSheet().environmentObject(vm)
            }
            .sheet(isPresented: $showDirectory) {
                StudioDirectorySheet(draft:$vm.chatDraft).environmentObject(vm)
            }
            .sheet(item: $movie, onDismiss: movieClosed) { movie in
                AgentMoviePlayer(url: movie.url)
            }
    }

    private func settingsClosed() {
        // Present Projects only after Settings is gone. Don't restart the
        // previous document while a different one is being opened.
        if vm.pendingAfterSettings == "projects", vm.wasPlayingBeforeSettings {
            resumeProjectPlayback = vm.documentEpoch
        }
        vm.resumeAfterSettings()
    }

    private func projectsClosed() {
        defer { resumeProjectPlayback = nil; packRequestEpoch = nil }
        // Never show a file picker behind the document sheet. Stage the
        // chosen pack in this window's composer only after dismissal.
        if packRequestEpoch == vm.documentEpoch, !sending {
            vm.chatImportKind = "document"
        }
        guard resumeProjectPlayback == vm.documentEpoch, scenePhase == .active, !vm.isPlaying else { return }
        vm.play()
    }

    private func openShortFilm() {
        let resume = vm.isPlaying || resumeVoicePlayback == vm.documentEpoch
        inputFocused = false
        cancelVoice()
        resumeFilmPlayback = resume ? vm.documentEpoch : nil
        vm.pause()
        showShortFilm = true
    }

    private func shortFilmClosed() {
        defer { resumeFilmPlayback = nil }
        guard resumeFilmPlayback == vm.documentEpoch, scenePhase == .active, !vm.isPlaying else { return }
        vm.play()
    }

    private func playMovie(_ url: URL) {
        guard !sending, !vm.isRecording else { return }
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else {
            receiptVisible = false
            vm.showToast("本机成片已移除，请重新导出。", error: true)
            return
        }
        inputFocused = false
        cancelVoice()
        resumeMoviePlayback = vm.isPlaying ? vm.documentEpoch : nil
        vm.pause()
        movie = AgentMovie(url: url)
    }

    private func movieClosed() {
        defer { resumeMoviePlayback = nil }
        guard resumeMoviePlayback == vm.documentEpoch, scenePhase == .active,
              !vm.isPlaying, !vm.filmAgent.isRunning else { return }
        vm.play()
    }

    // MARK: Contextual commands

    private func prepareMenuAction() {
        inputFocused = false
        cancelVoice()
    }

    @ViewBuilder private var chatActions: some View {
        if !receiptVisible, vm.filmDrawingOffer(basketID:attachments.filmBasketID) != nil {
            Button {
                prepareMenuAction()
                receiptVisible = true
            } label: {
                Label("查看续画进度", systemImage:"arrow.clockwise")
            }
            .accessibilityIdentifier("chat.agent.showRetry")
        }
        Button { prepareMenuAction(); vm.openSettings() } label: {
            Label("设置", systemImage: "gearshape")
        }.accessibilityIdentifier("chat.gearshape")
        Button { prepareMenuAction(); vm.showChatLog = true } label: {
            Label("展开对话", systemImage:"bubble.left.and.bubble.right")
        }.accessibilityIdentifier("chat.history")
        StudioDirectoryButton(draft:$vm.chatDraft) {
            prepareMenuAction()
            showDirectory = true
        }
        Button { openShortFilm() } label: {
            Label("分镜与配音", systemImage: "film")
        }
        .disabled(sending || vm.isRecording || vm.exportTask != nil || !attachments.isEmpty)
        .accessibilityIdentifier("chat.shortFilm")
        .accessibilityHint("预览分镜，确认后创建独立工程")
        Button {
            prepareMenuAction()
            vm.chatDirector = DirectorRequest(brief:vm.chatDraft)
        } label: {
            Label("选角与预演", systemImage:"movieclapper.fill")
        }
        .accessibilityIdentifier("chat.director")
        .disabled(sending || vm.isRecording || vm.exportTask != nil || !attachments.isEmpty)
        Button {
            let clock = vm.project.frameClock
            guard let count = clock.count(seconds:vm.project.duration), count > 0,
                  let position = Int(exactly:floor(vm.currentTime*clock.rate + 1e-7)) else { return }
            let first = min(count-1,max(0,position))
            let last = min(count-1,first+359)
            sendFromComposer("像素审片 \(first)到\(last)帧")
        } label: {
            Label("像素审片",systemImage:"film.stack")
        }
        .disabled(!vm.chatDraft.isEmpty || !attachments.isEmpty || sending || vm.isRecording ||
                  vm.baking || vm.renderQueue.isRunning || vm.exportTask != nil)
        .accessibilityIdentifier("chat.pictureQC")
        .accessibilityHint("从播放头起，检查最多 360 帧；确认后才开始渲染")
        if !vm.suggestions.isEmpty {
            Menu("快捷指令") {
                ForEach(vm.suggestions, id:\.self) { suggestion in
                    Button(suggestion) { sendFromComposer(suggestion) }
                        .accessibilityIdentifier("chat.chip." + suggestion)
                }
            }
            .disabled(sending || !vm.chatDraft.isEmpty || !attachments.isEmpty)
        }
    }

    // MARK: Persistent conversation

    private func taskPicker(compact: Bool) -> some View {
        Button {
            guard canBrowseTasks else { return }
            inputFocused = false
            showTasks = true
        } label: {
            if compact {
                chatIcon("bubble.left.and.bubble.right").foregroundStyle(Theme.text)
            } else {
                HStack(spacing: 7) {
                    Image(systemName: vm.chatBookUnavailable ? "exclamationmark.triangle" : "bubble.left.and.bubble.right")
                    Text(vm.activeChatSessionTitle).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                }
                .foregroundStyle(Theme.text)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .disabled(!canBrowseTasks)
        .opacity(canBrowseTasks ? 1 : 0.45)
        .accessibilityIdentifier("chat.tasks")
        .accessibilityLabel("任务会话")
        .accessibilityValue(vm.activeChatSessionTitle)
        .accessibilityHint(vm.chatBookUnavailable ? "本机记录无法读写，临时任务仅保留在当前窗口" : "切换任务，查看对话记录或管理任务")
    }

    private var taskStrip: some View {
        HStack(spacing: 14) {
            taskPicker(compact: false)
            Button { vm.showChatLog = true } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.accent)
            .accessibilityLabel("展开对话")
            .accessibilityIdentifier("chat.expand")
            Button { startTask() } label: {
                Label("新建任务", systemImage: "square.and.pencil")
                    .lineLimit(1).frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Theme.accent)
            .layoutPriority(1)
            .disabled(taskChangeBlock != nil)
            .opacity(taskChangeBlock == nil ? 1 : 0.45)
            .accessibilityIdentifier("chat.task.new")
            .accessibilityHint(taskChangeBlock ?? "新建独立对话，保留当前工程画布")
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 8)
    }

    private func bottomBar(height: CGFloat) -> some View {
        let compact = height < 500 || inputFocused || vm.showsToolDrawer
        let compressed = height < 225
        return VStack(spacing: compact ? 4 : 8) {
            if !vm.showChatLog && !compact && !sending { taskStrip }
            feedback(compact: compact, compressed: compressed)
            if !attachments.isEmpty || attachments.isBusy {
                ChatAttachmentStrip(draft: attachments)
                    .disabled(vm.filmAgent.isRunning)
            }
            if !compressed, !sending, inputFocused, vm.effectivePlannerKind == .cloud {
                Text(DirectorRequest.routes(vm.chatDraft)
                     ? "云端将收到故事文字和角色描述，可参考本任务近期创作请求。最多 8 次请求，可能计费。"
                     : "同一云端可参考本任务近期创作请求，不会发送完整对话记录。")
                    .font(.caption2).foregroundStyle(Theme.secondary).padding(.horizontal, 8)
                    .accessibilityIdentifier("chat.agent.cloudNotice")
            }
            if !vm.filmAgent.isRunning || !compressed {
                composer(lineLimit: vm.showChatLog ? (compressed ? 2 : 6) : (compressed ? 1 : compact ? 3 : 5),
                         compact: !vm.showChatLog && (compact || sending))
                    .disabled(vm.filmAgent.isRunning)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: vm.filmAgent.isRunning)
        .padding(.horizontal, 12).padding(.vertical, compressed ? 2 : 8)
        .frame(maxWidth: 760)
        .layoutPriority(1)
    }

    @ViewBuilder private func feedback(compact: Bool, compressed: Bool) -> some View {
        let film = vm.filmAgent
        if film.isRunning || (receiptVisible && !inputFocused && (film.outputURL != nil || film.failure != nil)) {
            let offer = vm.filmDrawingOffer(basketID:attachments.filmBasketID)
            AgentFilmCard(compact:compact, playMovie:playMovie, dismiss:{ receiptVisible = false },
                          offer:offer, canResume:canSubmit && !submitting && !vm.portableMediaBusy && !vm.baking,
                          resume:{ id in sendFromComposer(vm.chatDraft,continuing:id) })
        } else if let progress = vm.exportProgress {
            HStack(spacing: 12) {
                Text("正在导出").font(.footnote)
                ProgressView(value: progress).accessibilityLabel("导出进度")
                Button { vm.cancelExport() } label: { chatIcon("xmark.circle") }
                    .accessibilityLabel("取消导出").accessibilityIdentifier("chat.xmark.circle")
            }
            .padding(.leading, 14).animuseGlass()
        } else if vm.chatBusy || vm.isPlanning {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(submission?.isCancelled == true ? "正在停止…" : "正在处理请求…")
                    .font(.footnote).foregroundStyle(Theme.text)
                if let submission {
                    Button("取消", action: cancelSubmission)
                        .font(.footnote).frame(minWidth:44,minHeight:44)
                        .disabled(submission.isCancelled)
                        .accessibilityIdentifier("chat.request.cancel")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .animuseGlass()
        } else if let toast = vm.toast, !compressed {
            ToastView(text: toast, error: vm.toastIsError)
        } else if !vm.showChatLog, vm.showReplyCard, let last = vm.chatMessages.last, last.role == .assistant, !compressed {
            replyCard(last.text, lines: compact ? 3 : 6)
        } else if !vm.showChatLog && !compact && vm.chatMessages.isEmpty && vm.chatDraft.isEmpty &&
                    attachments.isEmpty && vm.previewScenario == nil && !voice.isListening {
            Button {
                vm.chatDraft = "做一段 6 秒的武松打虎动画短片"
                inputFocused = true
            } label: {
                Label("试试：做一段 6 秒的武松打虎动画短片", systemImage: "sparkles")
                    .font(.footnote).multilineTextAlignment(.leading)
                    .foregroundStyle(Theme.secondary).frame(minHeight:44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.example")
            .accessibilityHint("填入示例，不会自动发送")
        }
        if let url = vm.exportResult, !film.isRunning, url != film.outputURL, !inputFocused,
           !compressed, vm.exportProgress == nil {
            ShareLink(item:url) {
                Label("分享导出结果",systemImage:"square.and.arrow.up")
                    .font(.footnote.weight(.semibold)).frame(minHeight:44)
                    .padding(.horizontal, 14).animuseGlass()
            }.accessibilityLabel("分享导出结果")
        }
    }

    private func chatIcon(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.body.weight(.semibold))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func composer(lineLimit: Int, compact: Bool) -> some View {
        // A late input-method callback must not overwrite the next task's draft.
        let session = vm.activeChatSessionID, epoch = vm.documentEpoch
        let draft = Binding<String>(
            get: { vm.activeChatSessionID == session && vm.documentEpoch == epoch ? vm.chatDraft : "" },
            set: { if vm.activeChatSessionID == session && vm.documentEpoch == epoch { vm.chatDraft = $0 } }
        )
        let empty = vm.chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let disabled = submitting || !canSubmit || (empty && attachments.isEmpty)
        return HStack(alignment: .bottom, spacing: 2) {
            if compact { taskPicker(compact: true) }
            ChatAttachmentButton(draft: attachments) {
                inputFocused = false
                cancelVoice()
            }
            .disabled(submitting || sending || vm.isRecording)
            TextField(attachments.isEmpty ? "说说你想拍的故事…" : "想怎么用这些素材？", text: draft, axis: .vertical)
                .accessibilityIdentifier("chat.input")
                .lineLimit(1...lineLimit).font(.body).foregroundStyle(Theme.text)
                .focused($inputFocused).submitLabel(.send)
                .padding(.vertical, 9)
                .frame(minHeight: 44)
                .onSubmit {
                    guard vm.activeChatSessionID == session, vm.documentEpoch == epoch else { return }
                    sendFromComposer(vm.chatDraft)
                }
                .id(session)
            Button { toggleVoice() } label: {
                chatIcon(voice.isListening ? "waveform" : (voice.isPreparing || voice.isFinishing ? "hourglass" : "mic.fill"))
                    .foregroundStyle(voice.isListening ? Theme.red : Theme.text)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.mic")
            .accessibilityLabel(voice.isPreparing ? "取消语音授权" : voice.isListening ? "停止语音输入" : voice.isFinishing ? "取消语音识别" : "开始语音输入")
            .accessibilityHint(empty && attachments.isEmpty && vm.effectivePlannerKind != .cloud
                               ? "识别完成后发送" : "识别结果将填入草稿，请手动发送")
            .disabled(submitting || sending || vm.isRecording)
            Button { sendFromComposer(vm.chatDraft) } label: {
                Image(systemName: "arrow.up")
                    .font(.body.bold())
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(Theme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.send")
            .accessibilityLabel("发送")
            .disabled(disabled)
            .opacity(disabled ? 0.42 : 1)
        }
        .padding(5)
        .animuseGlass(cornerRadius: 27)
    }

    private func replyCard(_ text: String, lines: Int) -> some View {
        Button { vm.showChatLog = true } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).padding(.top, 2)
                Text(text).font(.footnote).foregroundStyle(Theme.text).multilineTextAlignment(.leading).lineLimit(lines)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up").font(.caption2).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("展开完整对话，可继续输入和发送")
        .animuseGlass(cornerRadius: 18)
    }

    // MARK: Voice

    private var voiceObscured: Bool {
        vm.pendingStudioReview != nil || vm.pendingStudioHandoff != nil || vm.showChatSettings ||
        showTasks || vm.showChatProjects || vm.showDiagLog || vm.showOnboarding ||
        vm.chatDirector != nil || vm.editorDirector != nil || vm.deskOpen || vm.filmAgent.isRunning ||
        attachments.isPresenting || showShortFilm || showDirectory || movie != nil || vm.showsToolDrawer
    }

    private func cancelVoice() {
        resumeVoicePlayback = nil
        voice.cancel()
        voice.clearError()
    }

    private func resumeVoiceIfNeeded() {
        defer { resumeVoicePlayback = nil }
        guard resumeVoicePlayback == vm.documentEpoch, scenePhase == .active,
              !voiceObscured, !vm.isPlaying else { return }
        vm.play()
    }

    private func sendFromComposer(_ text: String, continuing: UUID? = nil) {
        guard !submitting, !showTasks, canSubmit,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty else { return }
        // A return key and a tap can arrive before the async importer enters
        // its busy state. Reserve this exact draft now, not inside the Task.
        submitting = true
        inputFocused = false
        cancelVoice()
        if continuing == nil { receiptVisible = false }
        let epoch = vm.documentEpoch, session = vm.activeChatSessionID, draft = vm.chatDraft
        let media = attachments.items.map(\.id)
        submission = Task { @MainActor in
            defer {
                if Task.isCancelled, media.isEmpty, vm.documentEpoch == epoch,
                   vm.activeChatSessionID == session, vm.chatDraft.isEmpty {
                    vm.chatDraft = draft
                }
                submission = nil
                submitting = false
            }
            guard !Task.isCancelled, vm.documentEpoch == epoch, vm.activeChatSessionID == session,
                  !showTasks, vm.chatDraft == draft, canSubmit,
                  attachments.items.map(\.id) == media else { return }
            if let id = continuing {
                // Never fall through to a fresh board or a text-only run if a
                // picker, provider, project or draft changed since the tap.
                guard scenePhase == .active, text == draft,
                      vm.filmDrawingOffer(basketID:attachments.filmBasketID)?.id == id else { return }
                if media.isEmpty { await vm.continueConversationFilm(id) }
                else { _ = await attachments.submit(text,to:vm,continuing:id) }
                return
            }
            if await attachments.submit(text, to: vm) { return }
            // A caption is never a standalone instruction, even if the picker
            // was cleared by a document change or cancellation.
            guard !Task.isCancelled, media.isEmpty, attachments.isEmpty, vm.documentEpoch == epoch,
                  vm.activeChatSessionID == session, !showTasks,
                  vm.chatDraft == draft, canSubmit else { return }
            await vm.sendChat(text)
        }
    }

    private func cancelSubmission() {
        // Cancellation does not release the single-flight guard until the
        // controller/importer has actually returned and finished cleanup.
        submission?.cancel()
    }

    private func toggleVoice() {
        if voice.isFinishing { voice.cancel(); return }
        if voice.isListening || voice.isPreparing { voice.stop(); return }
        inputFocused = false
        vm.showsToolDrawer = false
        let maySend = attachments.isEmpty && !attachments.isBusy && vm.effectivePlannerKind != .cloud
        let epoch = vm.documentEpoch, session = vm.activeChatSessionID
        let draft = vm.chatDraft
        let hasDraft = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var lastDraft = draft
        resumeVoicePlayback = vm.isPlaying ? epoch : nil
        vm.pause()
        voice.start { [weak vm] partial in
            guard let vm, vm.documentEpoch == epoch, vm.activeChatSessionID == session,
                  vm.chatDraft == lastDraft else { return }
            lastDraft = hasDraft ? draft + " " + partial : partial
            vm.chatDraft = lastDraft
        } onFinal: { [weak vm] final in
            guard let vm, vm.documentEpoch == epoch, vm.activeChatSessionID == session,
                  vm.chatDraft == lastDraft else { return }
            vm.chatDraft = hasDraft ? draft + " " + final : final
            // Never auto-send text that was already in the editor before dictation.
            guard maySend, !hasDraft, !vm.chatBusy else { return }
            Task { @MainActor in
                guard scenePhase == .active, !voiceObscured, vm.documentEpoch == epoch,
                      vm.activeChatSessionID == session, vm.chatDraft == final else { return }
                guard attachments.isEmpty, !attachments.isBusy, vm.effectivePlannerKind != .cloud else { return }
                sendFromComposer(final)
            }
        }
        if !voice.isPreparing && !voice.isListening { resumeVoiceIfNeeded() }
    }
}

/// Only completed steps are displayed as complete. The current operation and
/// its progress always come from the running job, never a decorative timer.
private struct AgentFilmCard: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.scenePhase) private var phase
    @State private var expanded = false
    @State private var voicePrompt: FilmVoiceReview?
    let compact: Bool
    let playMovie: (URL) -> Void
    let dismiss: () -> Void
    let offer: FilmDrawingOffer?
    let canResume: Bool
    let resume: (UUID) -> Void

    var body: some View {
        let film = vm.filmAgent
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if film.isRunning {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: film.failure == nil ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(film.failure == nil ? Theme.green : Theme.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(film.status).font(.subheadline.weight(.semibold))
                        .lineLimit(compact ? 1 : 2)
                        .accessibilityIdentifier("chat.agent.status")
                    if film.isRunning, let value = film.progress, value.isFinite {
                        ProgressView(value: max(0, min(1, value)))
                            .accessibilityLabel("制作进度")
                    }
                }
                Spacer(minLength: 0)
                if !film.steps.isEmpty {
                    Button { expanded.toggle() } label: {
                        HStack(spacing: 4) {
                            Text("\(film.steps.count) 步").font(.footnote.monospacedDigit())
                            Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2)
                        }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("chat.agent.steps")
                    .accessibilityLabel(expanded ? "收起制作流程" : "查看制作流程")
                }
                if film.isRunning {
                    Button { vm.cancelFilmAgent() } label: {
                        Text("取消").font(.footnote.weight(.medium)).frame(minWidth: 44, minHeight: 44)
                    }.accessibilityIdentifier("chat.agent.cancel")
                } else {
                    Button(action: dismiss) {
                        Image(systemName:"xmark").frame(width:44,height:44)
                    }.accessibilityLabel("收起制作结果")
                }
            }
            if expanded {
                ScrollView {
                    AgentMilestones(steps:film.steps)
                }.frame(maxHeight: compact ? 72 : 142)
            } else if film.isRunning, !compact, let last = film.steps.last {
                Label(last, systemImage:"checkmark").font(.caption)
                    .lineLimit(2).foregroundStyle(Theme.secondary)
            }
            if !film.isRunning, let failure = film.failure {
                Text(failure).font(.footnote).foregroundStyle(Theme.secondary)
                    .lineLimit(expanded ? nil : compact ? 2 : 4)
                    .accessibilityIdentifier("chat.agent.failure")
                if let offer {
                    HStack(spacing: 10) {
                        Button {
                            guard phase == .active else { return }
                            resume(offer.id)
                        } label: {
                            Label("继续绘制", systemImage:"arrow.clockwise")
                                .font(.subheadline.weight(.semibold)).frame(minHeight:44)
                        }
                        .accessibilityIdentifier("chat.agent.retryDrawing")
                        .accessibilityHint("从第 \(offer.actor) 位角色继续，最多 \(offer.maximumRequests) 次模型请求，可能计费")
                        .disabled(!canResume || phase != .active)
                        Text("从第 \(offer.actor) 位角色继续\n最多 \(offer.maximumRequests) 次请求，可能计费")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
            } else if !film.isRunning, let url = film.outputURL {
                HStack(spacing: 12) {
                    Button { playMovie(url) } label: {
                        Label("播放成片", systemImage: "play.fill").frame(minHeight:44)
                    }
                    .accessibilityIdentifier("chat.agent.play")
                    ShareLink(item:url) {
                        Label("分享",systemImage:"square.and.arrow.up").frame(minHeight:44)
                    }
                    .accessibilityLabel("分享导出结果")
                    .accessibilityIdentifier("chat.agent.share")
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 6)
        .animuseGlass(cornerRadius: 19)
        .onChange(of: film.voiceReview?.id, initial:true) { _, _ in
            voicePrompt = vm.filmAgent.voiceReview
        }
        .alert("向小米请求一次配音？", isPresented: Binding(
            get: { voicePrompt != nil }, set: { if !$0 { voicePrompt = nil } }
        ), presenting: voicePrompt) { review in
            Button("确认发送") {
                vm.answerFilmVoice(review.id, approved: phase == .active)
            }.accessibilityIdentifier("chat.agent.voice.confirm")
            Button("取消制作", role: .cancel) {
                vm.answerFilmVoice(review.id, approved: false)
            }.accessibilityIdentifier("chat.agent.voice.cancel")
        } message: { review in
            let role = review.lead ? "主角台词" : "旁白"
            Text(verbatim: "小米 MiMo · \(MiMoTTS.model) · \(review.voice)\n\(role)：“\(review.line)”\n仅发送这句台词，不含工程和附件。可能消耗小米 API 额度，发送后取消也可能计费。")
        }
    }
}

private struct AgentMilestones: View {
    let steps: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(steps.indices, id: \.self) { index in
                HStack(alignment:.firstTextBaseline,spacing:8) {
                    Image(systemName:"checkmark").foregroundStyle(Theme.green)
                    Text(steps[index]).frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }
        .font(.footnote)
    }
}

private struct AgentMovie: Identifiable {
    let url: URL
    var id: URL { url }
}

/// Allocate a player only on an explicit tap. Pause it when a sheet is closed
/// or the window backgrounds so native canvas audio never doubles up.
private struct AgentMoviePlayer: View {
    let url: URL
    @State private var player: AVPlayer?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            VideoPlayer(player: player)
                .accessibilityIdentifier("chat.agent.player")
                .background(Color.black)
                .navigationTitle("成片")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { ShareLink(item: url) }
                }
        }
        .onAppear {
            let next = AVPlayer(url: url)
            player = next
            next.play()
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { player?.pause() } }
        .onDisappear { player?.pause(); player = nil }
        .preferredColorScheme(.dark)
    }
}

/// Settings and project history are secondary to the shared conversation.
struct ChatSettingsSheet: View {
    @State private var miMoSettings = false
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("大脑", selection: $vm.plannerKind) {
                        if OnDevicePlannerSupport.available { Text("端侧模型（离线、免费）").tag(PlannerKind.onDevice) }
                        Text("云端模型").tag(PlannerKind.cloud)
                        Text("内置指令（离线）").tag(PlannerKind.builtin)
                    }
                    .onChange(of: vm.plannerKind) { _, _ in vm.savePlannerSettings() }
                    if vm.plannerKind == .onDevice && !OnDevicePlannerSupport.available {
                        Label2(text: "这台设备的系统里没有端侧模型（需要 iOS 26 以上）。")
                    }
                    if vm.plannerKind == .cloud {
                        CloudProtocolRow()
                        CloudAddressRow()
                        CloudKeyRow()
                        CloudQuickButtonsRow()
                        CloudModelRow()
                        CloudStatusRow()
                        Label2(text: "云端短片会向你配置的服务发送故事文字和角色描述。含重试最多 8 次请求，可能计费。")
                    }
                } header: { Text("AI") }
                .listRowBackground(Theme.card)
                Section {
                    Button { vm.pendingAfterSettings = "projects"; dismiss() } label: { Label("我的工程", systemImage: "folder") }
                    Button { vm.saveCurrentDocument() } label: { Label("保存", systemImage: "tray.and.arrow.down") }
                    Button { vm.pendingAfterSettings = "tour"; dismiss() } label: {
                        Label("新手引导", systemImage: "questionmark.circle")
                    }
                    Button { vm.pendingAfterSettings = "history"; dismiss() } label: {
                        Label("对话历史", systemImage: "bubble.left.and.bubble.right")
                    }
                    NavigationLink {
                        PhoneDeveloperConsole().environmentObject(vm)
                    } label: {
                        Label("开发调试", systemImage: "hammer")
                    }
                    .accessibilityIdentifier("developer.open")
                    Button { vm.pendingAfterSettings = "log"; dismiss() } label: {
                        Label("诊断日志", systemImage: "doc.text.magnifyingglass")
                    }
                } header: {
                    Text("工程")
                } footer: {
                    Text("Animuse " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                }
                .listRowBackground(Theme.card)
                Section {
                    Button { miMoSettings = true } label: {
                        HStack {
                            Label("小米 MiMo 配音", systemImage: "waveform")
                            Spacer()
                            Text(vm.miMoAPIKey.isEmpty ? "未设置" : vm.miMoVoice)
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("mimo.settings")
                } header: { Text("短片声音") }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.workspaceBackdrop.ignoresSafeArea())
            .navigationTitle("设置")
            .sheet(isPresented: $miMoSettings) { MiMoVoiceSettings().environmentObject(vm) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

/// The canvas stays in place. Only the active task can own the composer,
/// the assistant's reply and the history displayed by ChatLogSheet.
private struct ChatTaskSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let block: () -> String?
    let canDiscard: () -> Bool
    let create: () -> Bool
    @State private var renaming: UUID?
    @State private var name = ""
    @State private var deleting: ChatTaskSummary?
    @State private var discarding: UUID?
    @State private var failure = ""

    var body: some View {
        NavigationStack {
            taskList
                .navigationTitle("任务会话")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }.accessibilityIdentifier("chat.tasks.close")
                    }
                }
        }
        .preferredColorScheme(.dark)
        .alert("重命名任务", isPresented: showing($renaming), presenting: renaming) { id in
            TextField("任务名称", text: $name).accessibilityIdentifier("chat.task.name")
            Button("保存") {
                guard block() == nil, vm.renameChatSession(id, title: name) else {
                    failed("未能保存名称，请检查任务状态。"); return
                }
                failure = ""
            }
            .disabled(!(1...48).contains(name.trimmingCharacters(in: .whitespacesAndNewlines).count))
            Button("取消", role: .cancel) {}
        } message: { _ in Text("请输入 1 至 48 个字符。") }
        .alert("删除任务？", isPresented: showing($deleting), presenting: deleting) { task in
            Button("删除任务", role: .destructive) {
                guard block() == nil, vm.deleteChatSession(task.id) else {
                    failed("未能删除任务，请先完成当前操作。"); return
                }
                failure = ""
            }
            Button("取消", role: .cancel) {}
        } message: { task in
            Text("将永久删除「\(task.title)」的对话、草稿和上下文。画布和其他任务不受影响。")
        }
        .alert("放弃续画进度？", isPresented: showing($discarding), presenting: discarding) { id in
            Button("放弃续画", role: .destructive) {
                guard vm.activeChatSessionID == id, canDiscard(), vm.filmAgent.hasDrawingHold else { return }
                vm.filmAgent = FilmAgentState()
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("未完成的绘制进度将无法恢复。保留对话、草稿、附件和画布。")
        }
    }

    private func failed(_ fallback: String) {
        failure = vm.toastIsError ? vm.toast ?? fallback : fallback
    }

    private func showing<T>(_ target: Binding<T?>) -> Binding<Bool> {
        Binding(get: { target.wrappedValue != nil }, set: { if !$0 { target.wrappedValue = nil } })
    }

    private var taskList: some View {
        let sessions = vm.chatSessions
        let limit = vm.chatSessionLimit
        let blocked = block()
        return List {
            Section {
                if vm.chatBookUnavailable {
                    Label("本机记录无法读写，临时任务仅保留在当前窗口。", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("chat.tasks.temporary")
                }
                if let blocked {
                    Text(blocked).font(.footnote).foregroundStyle(.secondary)
                    if vm.filmAgent.hasDrawingHold {
                        Button("放弃续画进度", role: .destructive) { discarding = vm.activeChatSessionID }
                            .disabled(!canDiscard())
                            .accessibilityIdentifier("chat.task.discardHold")
                    }
                }
                if sessions.count >= limit {
                    Text("每个工程最多 \(limit) 个任务。请先删除不需要的任务。").font(.footnote)
                }
                if !failure.isEmpty { Text(failure).font(.footnote).foregroundStyle(Theme.red) }
                Button {
                    guard create() else {
                        failed("未能新建，请检查任务数量和当前操作。"); return
                    }
                    dismiss()
                } label: {
                    Label("新建任务", systemImage: "square.and.pencil")
                }
                .disabled(blocked != nil || sessions.count >= limit)
                .accessibilityIdentifier("chat.task.create")
                Button {
                    vm.showChatLog = true
                    dismiss()
                } label: {
                    Label("打开当前对话", systemImage: "bubble.left.and.bubble.right")
                }
                .accessibilityIdentifier("chat.task.history")
            } footer: {
                Text(vm.chatBookUnavailable
                     ? "同一工程共用画布，临时任务的对话与草稿不会存档。"
                     : "同一工程共用画布。每个任务在本机单独保存草稿和最多 60 条消息。制片另建工程时只带入当前任务。")
            }
            Section {
                ForEach(sessions, id: \.id) { task in
                    taskRow(task, blocked: blocked != nil)
                }
            } header: {
                Text("本工程 · \(sessions.count) 个任务")
            } footer: {
                Text("同一云端可参考本任务此前发给它的近期创作请求。不会把完整对话、草稿、附件或台词作为历史发送。")
            }
        }
        .accessibilityIdentifier("chat.tasks.list")
    }

    private func taskRow(_ task: ChatTaskSummary, blocked: Bool) -> some View {
        let current = task.id == vm.activeChatSessionID
        let stamp = task.updatedAt.formatted(date: .abbreviated, time: .shortened)
        let detail = "\(task.count) 条消息" + (task.hasDraft ? " · 草稿" : "") + " · " + stamp
        return HStack(spacing: 6) {
            Button {
                if current { dismiss(); return }
                guard block() == nil, vm.selectChatSession(task.id) else {
                    failed("未能切换，请检查任务状态。"); return
                }
                dismiss()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: current ? "checkmark.circle.fill" : "bubble.left")
                        .foregroundStyle(current ? Theme.accent : Theme.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.title).font(.body.weight(.medium)).lineLimit(2)
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                }
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!current && blocked)
            .accessibilityLabel(task.title)
            .accessibilityValue((current ? "当前任务，" : "") + detail)
            .accessibilityHint(current ? "返回当前任务" : "切换到这个任务")
            .accessibilityIdentifier("chat.task.select." + task.id.uuidString)
            Menu {
                Button {
                    name = task.title
                    renaming = task.id
                } label: {
                    Label("重命名", systemImage: "pencil")
                }
                Button(role: .destructive) { deleting = task } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .disabled(blocked)
            .accessibilityLabel("管理任务：\(task.title)")
            .accessibilityIdentifier("chat.task.actions." + task.id.uuidString)
        }
    }
}

/// Large live conversation surface. It never owns another text field or
/// submission task: the workspace composer remains mounted below it.
private struct ExpandedChatTranscript: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let block: () -> String?
    let close: () -> Void
    let tasks: () -> Void
    let newTask: () -> Void
    @State private var clearing: UUID?
    @State private var clearFailure: String?
    @State private var followsLatest = true
    @State private var atBottom = true

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider2()
            transcript
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.workspaceBackdrop.ignoresSafeArea())
        .alert("清空当前任务？", isPresented: Binding(
            get: { clearing != nil }, set: { if !$0 { clearing = nil } }
        ), presenting: clearing) { id in
            Button("清空本任务", role: .destructive) {
                guard id == vm.activeChatSessionID, block() == nil else { return }
                clearFailure = vm.clearCurrentChatSession() ? nil : (vm.toast ?? "未能清空任务。")
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("只清空本任务的对话、草稿和上下文。画布和其他任务保持不变。")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: close) {
                Image(systemName: "chevron.down")
                    .frame(width: 44, height: 44)
                    .animuseGlass()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
            .accessibilityHint("返回动画画布")
            VStack(alignment: .leading, spacing: 2) {
                Text("对话").font(.headline)
                    .accessibilityIdentifier("chat.expanded.title")
                Text(vm.activeChatSessionTitle).font(.caption)
                    .foregroundStyle(Theme.secondary).lineLimit(1)
                    .accessibilityIdentifier("chat.history.title")
            }
            Spacer(minLength: 0)
            Menu {
                Button("切换任务", action: tasks).disabled(block() != nil)
                Button("新建任务", action: newTask).disabled(block() != nil)
                Button("清空", role: .destructive) { clearing = vm.activeChatSessionID }
                    .disabled(block() != nil || (vm.chatMessages.isEmpty && vm.chatDraft.isEmpty))
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).animuseGlass()
            }
            .accessibilityLabel("对话管理")
            .accessibilityIdentifier("chat.expanded.menu")
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if vm.chatMessages.isEmpty {
                        Text("开始对话，告诉我你想制作什么动画。")
                            .font(.body).foregroundStyle(Theme.secondary)
                            .accessibilityIdentifier("chat.history.empty")
                    }
                    if let clearFailure {
                        Text(clearFailure).font(.footnote).foregroundStyle(Theme.red)
                    }
                    ForEach(vm.chatMessages) { message in
                        messageRow(message)
                    }
                    Color.clear.frame(height: 1)
                        .id("chat.transcript.bottom")
                        .onAppear { atBottom = true }
                        .onDisappear { atBottom = false }
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("chat.transcript")
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in
                followsLatest = false
            }.onEnded { _ in
                if atBottom { followsLatest = true }
            })
            .onAppear { proxy.scrollTo("chat.transcript.bottom", anchor: .bottom) }
            .onChange(of: vm.activeChatSessionID) { _, _ in
                followsLatest = true
                proxy.scrollTo("chat.transcript.bottom", anchor: .bottom)
            }
            .onChange(of: vm.chatMessages.last?.id) { _, _ in
                if followsLatest || vm.chatMessages.last?.role == .user {
                    followsLatest = true
                    scrollToLatest(proxy)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !atBottom && !vm.chatMessages.isEmpty {
                    Button {
                        followsLatest = true
                        scrollToLatest(proxy)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .animuseGlass()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.text)
                    .accessibilityLabel("跳到最新消息")
                    .padding(10)
                }
            }
        }
    }

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            proxy.scrollTo("chat.transcript.bottom", anchor: .bottom)
        }
    }

    private func messageRow(_ message: ChatMessage) -> some View {
        let user = message.role == .user
        return HStack(alignment: .top, spacing: 0) {
            if user { Spacer(minLength: 36) }
            VStack(alignment: .leading, spacing: 6) {
                if !user {
                    Label("Animuse", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                }
                Text(message.text)
                    .font(.body)
                    .foregroundStyle(user ? Color.black : Theme.text)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, user ? 14 : 0)
                    .padding(.vertical, user ? 10 : 2)
                    .background {
                        if user {
                            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.accent)
                        }
                    }
            }
            if !user { Spacer(minLength: 0) }
        }
        .id(message.id)
    }
}

/// Read-only transcript retained for existing callers.
struct ChatLogSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let block: () -> String?
    @State private var clearing: UUID?
    @State private var clearFailure: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    Text("任务：\(vm.activeChatSessionTitle)").font(.headline)
                        .accessibilityIdentifier("chat.history.title")
                    if vm.chatMessages.isEmpty {
                        Text("这个任务还没有对话。").foregroundStyle(Theme.secondary)
                            .accessibilityIdentifier("chat.history.empty")
                    }
                    if let clearFailure { Text(clearFailure).font(.footnote).foregroundStyle(Theme.red) }
                    if let reason = block() {
                        Text(reason).font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    if !vm.chatMessages.isEmpty && (!vm.filmAgent.steps.isEmpty || vm.filmAgent.outputURL != nil) {
                        DisclosureGroup("最近一次制作流程") {
                            AgentMilestones(steps: vm.filmAgent.steps)
                            if let url = vm.filmAgent.outputURL {
                                ShareLink(item:url) { Label("分享成片",systemImage:"square.and.arrow.up") }
                            }
                        }
                    }
                    ForEach(vm.chatMessages) { message in
                        HStack {
                            if message.role == .user { Spacer(minLength: 40) }
                            Text(message.text).font(.subheadline)
                                .foregroundStyle(message.role == .user ? .black : Theme.text)
                                .padding(.horizontal, 13).padding(.vertical, 9)
                                .background(message.role == .user ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.card),
                                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            if message.role == .assistant { Spacer(minLength: 40) }
                        }
                    }
                }
                .padding(14)
            }
            .background(Theme.background)
            .navigationTitle("对话记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("清空") { clearing = vm.activeChatSessionID }
                        .disabled(block() != nil || (vm.chatMessages.isEmpty && vm.chatDraft.isEmpty))
                }
            }
            .alert("清空当前任务？", isPresented: Binding(
                get: { clearing != nil }, set: { if !$0 { clearing = nil } }
            ), presenting: clearing) { id in
                Button("清空本任务", role: .destructive) {
                    guard id == vm.activeChatSessionID, block() == nil else { return }
                    clearFailure = vm.clearCurrentChatSession() ? nil : (vm.toast ?? "未能清空任务。")
                }
                Button("取消", role: .cancel) {}
            } message: { _ in
                Text("将重置任务名称，删除本任务的对话、草稿和上下文。画布和其他任务不受影响。")
            }
        }
        .preferredColorScheme(.dark)
    }
}
