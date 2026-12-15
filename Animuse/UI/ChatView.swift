import SwiftUI
import AVKit

/// The conversation remains mounted when a tool is requested. There is one
/// editing surface, one submit path, and one presenter for every review.
struct ChatView: View {
    @EnvironmentObject var vm: AppModel
    @StateObject private var voice = VoiceInput()
    @StateObject private var attachments = ChatAttachmentDraft()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var resumeVoicePlayback: UUID?
    @State private var resumeProjectPlayback: UUID?
    @State private var packRequestEpoch: UUID?
    @State private var showShortFilm = false
    @State private var resumeFilmPlayback: UUID?
    @State private var showDirectory = false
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

    private var workspace: some View {
        GeometryReader { window in
            VStack(spacing: 0) {
                ContentView(typing: inputFocused, locked: sending, dismissKeyboard: { inputFocused = false }) {
                    chatActions
                }
                bottomBar(height: window.size.height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .tint(Theme.accent)
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            vm.logLaunchOnce()
            if !vm.isPlaying && !vm.filmAgent.isRunning && !ProcessInfo.processInfo.arguments.contains("-ui-test-paused") {
                vm.play()
            }
            // The optional tour is available in Settings; first launch goes directly to the canvas.
        }
        .onChange(of: vm.keyboardDismissRequest) { _, _ in inputFocused = false }
        .onChange(of: vm.documentEpoch) { _, _ in
            cancelVoice()
            attachments.reset()
            movie = nil
            resumeMoviePlayback = nil
            receiptVisible = vm.filmAgent.isRunning
        }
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
            .sheet(isPresented: $vm.showChatLog) { ChatLogSheet().environmentObject(vm) }
            .sheet(isPresented: $vm.showChatProjects, onDismiss: projectsClosed) {
                DocumentSheet { packRequestEpoch = vm.documentEpoch }.environmentObject(vm)
            }
            .sheet(item:$vm.chatDirector) { DirectorSheet(request:$0).environmentObject(vm) }
            .sheet(isPresented: $vm.showDiagLog) { DiagLogSheet().environmentObject(vm) }
    }

    var body: some View {
        presentationHost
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
            Label("对话记录", systemImage:"bubble.left.and.bubble.right")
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

    private func bottomBar(height: CGFloat) -> some View {
        let compact = height < 500 || inputFocused || vm.showsToolDrawer
        let compressed = height < 225
        return VStack(spacing: compact ? 4 : 8) {
            feedback(compact: compact, compressed: compressed)
            if !attachments.isEmpty || attachments.isBusy {
                ChatAttachmentStrip(draft: attachments)
                    .disabled(vm.filmAgent.isRunning)
            }
            if !compressed, !sending, inputFocused, vm.effectivePlannerKind == .cloud,
               DirectorRequest.routes(vm.chatDraft) {
                Text("云端将收到故事文字和角色描述，最多 8 次请求，可能计费。")
                    .font(.caption2).foregroundStyle(Theme.secondary).padding(.horizontal, 8)
                    .accessibilityIdentifier("chat.agent.cloudNotice")
            }
            if !vm.filmAgent.isRunning || !compressed {
                composer(lineLimit: compressed ? 1 : compact ? 2 : 5)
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
        } else if vm.showReplyCard, let last = vm.chatMessages.last, last.role == .assistant, !compressed {
            replyCard(last.text, lines: compact ? 1 : 4)
        } else if !compact && vm.chatMessages.isEmpty && vm.chatDraft.isEmpty &&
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

    private func composer(lineLimit: Int) -> some View {
        let empty = vm.chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let disabled = submitting || !canSubmit || (empty && attachments.isEmpty)
        return HStack(alignment: .bottom, spacing: 2) {
            ChatAttachmentButton(draft: attachments) {
                inputFocused = false
                cancelVoice()
            }
            .disabled(submitting || sending || vm.isRecording)
            TextField(attachments.isEmpty ? "说说你想拍的故事…" : "想怎么用这些素材？", text: $vm.chatDraft, axis: .vertical)
                .accessibilityIdentifier("chat.input")
                .lineLimit(1...lineLimit).font(.body).foregroundStyle(Theme.text)
                .focused($inputFocused).submitLabel(.send)
                .padding(.vertical, 9)
                .frame(minHeight: 44)
                .onSubmit { sendFromComposer(vm.chatDraft) }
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
        .accessibilityHint("打开完整对话记录")
        .animuseGlass(cornerRadius: 18)
    }

    // MARK: Voice

    private var voiceObscured: Bool {
        vm.pendingStudioReview != nil || vm.pendingStudioHandoff != nil || vm.showChatSettings ||
        vm.showChatLog || vm.showChatProjects || vm.showDiagLog || vm.showOnboarding ||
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
        guard !submitting, canSubmit,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty else { return }
        // A return key and a tap can arrive before the async importer enters
        // its busy state. Reserve this exact draft now, not inside the Task.
        submitting = true
        inputFocused = false
        cancelVoice()
        if continuing == nil { receiptVisible = false }
        let epoch = vm.documentEpoch, draft = vm.chatDraft
        let media = attachments.items.map(\.id)
        submission = Task { @MainActor in
            defer {
                if Task.isCancelled, media.isEmpty, vm.documentEpoch == epoch, vm.chatDraft.isEmpty {
                    vm.chatDraft = draft
                }
                submission = nil
                submitting = false
            }
            guard !Task.isCancelled, vm.documentEpoch == epoch, vm.chatDraft == draft, canSubmit,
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
        let epoch = vm.documentEpoch
        let draft = vm.chatDraft
        let hasDraft = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var lastDraft = draft
        resumeVoicePlayback = vm.isPlaying ? epoch : nil
        vm.pause()
        voice.start { [weak vm] partial in
            guard let vm, vm.documentEpoch == epoch, vm.chatDraft == lastDraft else { return }
            lastDraft = hasDraft ? draft + " " + partial : partial
            vm.chatDraft = lastDraft
        } onFinal: { [weak vm] final in
            guard let vm, vm.documentEpoch == epoch, vm.chatDraft == lastDraft else { return }
            vm.chatDraft = hasDraft ? draft + " " + final : final
            // Never auto-send text that was already in the editor before dictation.
            guard maySend, !hasDraft, !vm.chatBusy else { return }
            Task { @MainActor in
                guard vm.documentEpoch == epoch, vm.chatDraft == final else { return }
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
                Section {
                    Button { vm.pendingAfterSettings = "projects"; dismiss() } label: { Label("我的工程", systemImage: "folder") }
                    Button { vm.saveCurrentDocument() } label: { Label("保存", systemImage: "tray.and.arrow.down") }
                    Button { vm.pendingAfterSettings = "tour"; dismiss() } label: {
                        Label("新手引导", systemImage: "questionmark.circle")
                    }
                    Button { vm.pendingAfterSettings = "history"; dismiss() } label: {
                        Label("对话历史", systemImage: "bubble.left.and.bubble.right")
                    }
                    Button { vm.pendingAfterSettings = "log"; dismiss() } label: {
                        Label("诊断日志", systemImage: "doc.text.magnifyingglass")
                    }
                } header: {
                    Text("工程")
                } footer: {
                    Text("Animuse " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                }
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
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("设置")
            .sheet(isPresented: $miMoSettings) { MiMoVoiceSettings().environmentObject(vm) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

/// The conversation so far.
struct ChatLogSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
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
                ToolbarItem(placement: .primaryAction) { Button("清空") {
                    vm.chatMessages = []
                    vm.showReplyCard = false
                    if vm.filmAgent.hasDrawingHold { vm.filmAgent = FilmAgentState() }
                } }
            }
        }
        .preferredColorScheme(.dark)
    }
}
