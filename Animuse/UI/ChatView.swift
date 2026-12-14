import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// The whole interface: the stage, a one-line request box, and the assistant's reply.
struct ChatView: View {
    @EnvironmentObject var vm: AppModel
    @StateObject private var voice = VoiceInput()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var resumeVoicePlayback: UUID?
    @State private var resumeProjectPlayback: UUID?
    @State private var showShortFilm = false
    @State private var resumeFilmPlayback: UUID?
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var showFile = false
    @State private var fileTypes: [UTType] = [.image]
    @State private var fileAllowsMany = false
    @State private var fileKind = "psd"
    @State private var importEpoch: UUID?
    @State private var pinchBase = 1.0
    @State private var pinching = false
    @State private var rotationBase = 0.0
    @State private var rotating = false
    @State private var panBase: AppModel.ViewState?
    @FocusState private var inputFocused: Bool

    private var workspace: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            stage
            GeometryReader { geo in
                VStack(spacing: 0) {
                    if !inputFocused || geo.size.height >= 176 {
                        topBar
                    }
                    Spacer(minLength: 0)
                    bottomBar(height: geo.size.height)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .tint(Theme.accent)
        .onAppear {
            vm.logLaunchOnce()
            if !vm.isPlaying && !ProcessInfo.processInfo.arguments.contains("-ui-test-paused") { vm.play() }
            // First launch: four cards that each run a sample with one tap.
            let args = CommandLine.arguments
            let automated = args.contains("-preview") || args.contains { $0.hasPrefix("-ui-test") }
            if !vm.onboardingSeen && !automated { vm.showOnboarding = true }
        }
        .onChange(of: vm.keyboardDismissRequest) { _, _ in inputFocused = false }
        .onChange(of: vm.documentEpoch) { _, _ in
            cancelVoice()
            importEpoch = nil
            photoItem = nil
            showPhotos = false
            showFile = false
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { cancelVoice() } }
        .onChange(of: voiceObscured) { _, obscured in if obscured { cancelVoice() } }
        .onChange(of: inputFocused) { _, focused in if focused { voice.cancel() } }
        .onChange(of: voice.isPreparing || voice.isListening) { _, busy in if !busy { resumeVoiceIfNeeded() } }
        .onDisappear { cancelVoice() }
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
        .modifier(StudioReviewPresenter(advanced: false))
        .sheet(isPresented: $vm.showChatSettings, onDismiss: settingsClosed) { ChatSettingsSheet().environmentObject(vm) }
        .sheet(isPresented: $vm.showChatLog) { ChatLogSheet().environmentObject(vm) }
        .sheet(isPresented: $vm.showChatProjects, onDismiss: projectsClosed) { DocumentSheet().environmentObject(vm) }
        .sheet(item:$vm.chatDirector) { DirectorSheet(request:$0).environmentObject(vm) }
        .sheet(isPresented: $vm.showDiagLog) { DiagLogSheet().environmentObject(vm) }
        .sheet(isPresented: $showShortFilm, onDismiss: shortFilmClosed) {
            ShortFilmSheet().environmentObject(vm)
        }
        .fullScreenCover(isPresented: $vm.showAdvanced) {
            ContentView().environmentObject(vm)
        }
    }

    var body: some View {
        presentationHost
            .onChange(of: vm.chatImportKind) { _, kind in beginImport(kind) }
            .onChange(of: photoItem) { _, item in importPhoto(item) }
            .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
            .fileImporter(isPresented: $showFile, allowedContentTypes: fileTypes,
                          allowsMultipleSelection: fileAllowsMany) { result in
                finishFileImport(result)
            }
    }

    // MARK: Import presentation

    private func beginImport(_ kind: String) {
        guard !kind.isEmpty else { return }
        defer { vm.chatImportKind = "" }
        fileKind = kind
        importEpoch = vm.documentEpoch
        if kind == "image" {
            photoItem = nil
            showPhotos = true
            return
        }
        switch kind {
        case "psd": fileTypes = [UTType(filenameExtension: "psd") ?? .data]
        case "video": fileTypes = [.movie, .video]
        case "audio": fileTypes = [.audio]
        case "sequence": fileTypes = [.image]
        case "svg": fileTypes = [UTType.svg]
        default: return
        }
        fileAllowsMany = kind == "sequence"
        showFile = true
    }

    private func importPhoto(_ item: PhotosPickerItem?) {
        guard let item, let epoch = importEpoch else { return }
        Task { @MainActor in
            let data = try? await item.loadTransferable(type: Data.self)
            // A slow iCloud photo must not land in a new document or
            // overwrite a more recent photo selected in the same window.
            guard vm.documentEpoch == epoch, photoItem == item else { return }
            photoItem = nil
            if let data, let image = UIImage(data: data) { vm.chatImportedImage(image) }
            else { vm.showToast("无法读取所选照片，请换一张再试。", error: true) }
        }
    }

    private func finishFileImport(_ result: Result<[URL], Error>) {
        guard importEpoch == vm.documentEpoch else { return }
        switch result {
        case .success(let urls):
            guard let first = urls.first else { return }
            if fileKind == "sequence" {
                vm.importSequence(urls: urls, hold: 2)
                vm.assistantNote("正在按文件名顺序导入序列帧。")
            } else {
                vm.chatImportedFile(kind: fileKind, url: first)
            }
        case .failure(let error):
            let reason = error as NSError
            if reason.domain != NSCocoaErrorDomain || reason.code != NSUserCancelledError {
                vm.showToast(error.localizedDescription, error: true)
            }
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
        defer { resumeProjectPlayback = nil }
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

    // MARK: Stage (view only – nothing here edits the scene)

    private var stage: some View {
        GeometryReader { geo in
            ZStack {
                Checkerboard()
                MetalCanvas(renderer: vm.renderer)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { vm.fitView() }
            .onTapGesture { inputFocused = false }
            .accessibilityElement()
            .accessibilityLabel("动画预览")
            .accessibilityAction(named: "适合画布") { vm.fitView() }
            .simultaneousGesture(MagnifyGesture()
                .onChanged { v in
                    if !pinching { pinching = true; pinchBase = vm.viewZoom }
                    vm.viewZoom = max(0.2, min(8, pinchBase * v.magnification))
                }
                .onEnded { _ in pinching = false })
            .simultaneousGesture(RotationGesture()
                .onChanged { r in
                    if !rotating { rotating = true; rotationBase = vm.viewRotation }
                    vm.viewRotation = rotationBase + Double(r.radians)
                }
                .onEnded { _ in rotating = false })
            .gesture(DragGesture(minimumDistance: 14)
                .onChanged { v in
                    if panBase == nil { panBase = vm.viewState(pose: vm.pose, size: geo.size) }
                    guard let base = panBase else { return }
                    // Convert the displacement through the original inverse
                    // transform, including rotation, instead of only its scale.
                    let start = base.world(fromScreen: Vec2(v.startLocation.x, v.startLocation.y))
                    let end = base.world(fromScreen: Vec2(v.location.x, v.location.y))
                    vm.viewCenter = base.center + (start - end)
                }
                .onEnded { _ in panBase = nil })
            .clipped()
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        AnimuseGlassGroup(spacing: 4) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Circle().fill(vm.chatBusy ? Theme.accent : Theme.green)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(vm.documentName.isEmpty ? "Animuse" : vm.documentName)
                            .font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                        if let progress = vm.exportProgress {
                            ProgressView(value: progress)
                                .frame(maxWidth: 120)
                                .accessibilityLabel("导出进度")
                        }
                    }
                }
                .padding(.horizontal, 13)
                .frame(minHeight: 44)
                .animuseGlass()
                .allowsHitTesting(false)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    if vm.exportProgress != nil {
                        actionButton("xmark.circle", title: "取消导出") { vm.cancelExport() }
                    }
                    if let url = vm.exportResult {
                        ShareLink(item: url) {
                            chatIcon("square.and.arrow.up").foregroundStyle(Theme.accent)
                        }
                        .accessibilityLabel("分享导出结果")
                    }
                    actionButton("arrow.uturn.backward", title: "撤销", disabled: !vm.history.canUndo || vm.chatBusy) { vm.undo() }
                    actionButton("arrow.uturn.forward", title: "重做", disabled: !vm.history.canRedo || vm.chatBusy) { vm.redo() }
                    Divider().frame(height: 20)
                    actionButton("slider.horizontal.3", title: "高级模式") { vm.pause(); vm.showAdvanced = true }
                    actionButton("gearshape", title: "设置") { vm.openSettings() }
                }
                .animuseGlass()
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func chatIcon(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.body.weight(.semibold))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func actionButton(_ icon: String, title: String, disabled: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) { chatIcon(icon) }
            .buttonStyle(.plain)
            .disabled(disabled).opacity(disabled ? 0.4 : 1)
            .accessibilityLabel(title)
            .accessibilityIdentifier("chat." + icon)
    }

    // Leave the center of the stage free so that the sample can be seen and
    // manipulated even before the first message.
    private var firstPrompt: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles").font(.title2).foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("说一句话，角色就会动").font(.headline).foregroundStyle(Theme.text)
                Text("比如：挥挥手，然后跳两下").font(.subheadline).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .animuseGlass(cornerRadius: 22)
        .allowsHitTesting(false)
    }

    private func bottomBar(height: CGFloat) -> some View {
        let compact = height < 500 || inputFocused
        let compressed = height < 225
        return VStack(spacing: compact ? 6 : 10) {
            if let toast = vm.toast, !compressed {
                ToastView(text: toast, error: vm.toastIsError)
            } else if vm.chatBusy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在制作…").font(.footnote).foregroundStyle(Theme.text)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .animuseGlass()
                .allowsHitTesting(false)
            } else if vm.showReplyCard, let last = vm.chatMessages.last, last.role == .assistant {
                replyCard(last.text, lines: compact ? 1 : 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            } else if !compact && vm.chatMessages.isEmpty && vm.previewScenario == nil {
                firstPrompt
            }
            if !compressed || !inputFocused {
                suggestions
            }
            composer(lineLimit: compressed ? 1 : compact ? 2 : 5)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: vm.chatBusy)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: vm.showReplyCard)
        .padding(.horizontal, 12).padding(.bottom, compressed ? 2 : 8)
        .frame(maxWidth: 760)
    }

    private var suggestions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            AnimuseGlassGroup(spacing: 4) {
                HStack(spacing: 8) {
                    Button {
                        inputFocused = false
                        cancelVoice()
                        vm.chatDirector = DirectorRequest(brief:vm.chatDraft)
                    } label: {
                        Label("动画导演",systemImage:"movieclapper.fill")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                            .padding(.horizontal,14).frame(minHeight:44)
                    }
                    .buttonStyle(.plain).animuseGlass()
                    .accessibilityIdentifier("chat.director")
                    .disabled(vm.chatBusy || vm.isPlanning || vm.isRecording || vm.exportTask != nil)
                    StudioDirectoryButton(draft:$vm.chatDraft).animuseGlass()
                    Button(action: openShortFilm) {
                        Label("AI 短片", systemImage: "film")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .animuseGlass()
                    .disabled(vm.chatBusy || vm.isPlanning || vm.isRecording || vm.exportTask != nil)
                    .accessibilityIdentifier("chat.shortFilm")
                    .accessibilityHint("预览分镜，确认后创建独立工程")
                    Button {
                        let clock = vm.project.frameClock
                        guard let count = clock.count(seconds:vm.project.duration),
                              let position = Int(exactly:floor(vm.currentTime*clock.rate + 1e-7)) else { return }
                        let first = min(count-1,max(0,position))
                        let last = min(count-1,first+359)
                        sendFromComposer("像素审片 \(first)到\(last)帧")
                    } label: {
                        Label("像素审片",systemImage:"film.stack")
                            .font(.footnote.weight(.medium)).foregroundStyle(Theme.text)
                            .padding(.horizontal,14).frame(minHeight:44).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).animuseGlass()
                    .disabled(!vm.chatDraft.isEmpty || vm.chatBusy || vm.isPlanning || vm.isRecording ||
                              vm.baking || vm.renderQueue.isRunning || vm.exportTask != nil)
                    .accessibilityIdentifier("chat.pictureQC")
                    .accessibilityHint("从播放头起，检查最多 360 帧；确认后才开始渲染")
                    ForEach(vm.suggestions, id: \.self) { suggestion in
                        Button { sendFromComposer(suggestion) } label: {
                            Text(suggestion)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .animuseGlass()
                        .disabled(vm.chatBusy)
                        .accessibilityIdentifier("chat.chip." + suggestion)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func composer(lineLimit: Int) -> some View {
        let disabled = vm.chatBusy || vm.chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 4) {
            TextField("描述你想要的动画…", text: $vm.chatDraft, axis: .vertical)
                .accessibilityIdentifier("chat.input")
                .lineLimit(1...lineLimit).font(.body).foregroundStyle(Theme.text)
                .focused($inputFocused).submitLabel(.send)
                .padding(.leading, 14).padding(.vertical, 9)
                .frame(minHeight: 44)
                .onSubmit { sendFromComposer(vm.chatDraft) }
            Button { toggleVoice() } label: {
                chatIcon(voice.isListening ? "waveform" : (voice.isPreparing || voice.isFinishing ? "hourglass" : "mic.fill"))
                    .foregroundStyle(voice.isListening ? Theme.red : Theme.text)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.mic")
            .accessibilityLabel(voice.isPreparing ? "取消语音授权" : voice.isListening ? "停止语音输入" : voice.isFinishing ? "取消语音识别" : "开始语音输入")
            .accessibilityHint(vm.chatDraft.isEmpty ? "识别完成后发送" : "识别结果追加到草稿")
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
        vm.pendingStudioReview != nil || vm.pendingStudioHandoff != nil || vm.showAdvanced || vm.showChatSettings || vm.showChatLog || vm.showChatProjects ||
            vm.showDiagLog || vm.showOnboarding || showPhotos || showFile || showShortFilm || vm.chatDirector != nil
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

    private func sendFromComposer(_ text: String) {
        voice.cancel()
        let epoch = vm.documentEpoch
        Task {
            guard vm.documentEpoch == epoch else { return }
            await vm.sendChat(text)
        }
    }

    private func toggleVoice() {
        if voice.isFinishing { voice.cancel(); return }
        if voice.isListening || voice.isPreparing { voice.stop(); return }
        inputFocused = false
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
            guard !hasDraft, !vm.chatBusy else { return }
            Task { @MainActor in
                guard vm.documentEpoch == epoch, vm.chatDraft == final else { return }
                await vm.sendChat(final)
            }
        }
        if !voice.isPreparing && !voice.isListening { resumeVoiceIfNeeded() }
    }
}

/// Settings: which brain answers, the cloud key, projects, and the door to the manual editor.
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
                        Text("云端模型（更聪明）").tag(PlannerKind.cloud)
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
                    }
                } header: { Text("AI") }
                Section {
                    Button { vm.pendingAfterSettings = "projects"; dismiss() } label: { Label("我的工程", systemImage: "folder") }
                    Button { vm.saveCurrentDocument() } label: { Label("保存", systemImage: "tray.and.arrow.down") }
                    Button { vm.pause(); vm.pendingAfterSettings = "advanced"; dismiss() } label: {
                        Label("高级模式（手动 K 帧、笔刷、时间轴）", systemImage: "slider.horizontal.3")
                    }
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
                ToolbarItem(placement: .primaryAction) { Button("清空") { vm.chatMessages = []; vm.showReplyCard = false } }
            }
        }
        .preferredColorScheme(.dark)
    }
}
