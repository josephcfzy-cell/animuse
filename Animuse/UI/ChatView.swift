import SwiftUI
import AVKit
import CoreTransferable
import UniformTypeIdentifiers

/// SwiftUI can lay out this row repeatedly; never scan large files in body.
/// Check the native receipt when a share actually requests the file. Series
/// artifacts are app-private. Do not grant access to the original for editing.
private struct ReviewedSeriesArtifact: Transferable {
    let url:URL
    let digest:String
    let movie:Bool
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType:.mpeg4Movie) { item in
            let url = try await checkedURL(item)
            return SentTransferredFile(url,allowAccessingOriginalFile:false)
        }.exportingCondition { $0.movie }
        FileRepresentation(exportedContentType:.data) { item in
            let url = try await checkedURL(item)
            return SentTransferredFile(url,allowAccessingOriginalFile:false)
        }.exportingCondition { !$0.movie }
    }
    private static func checkedURL(_ item:Self) async throws -> URL {
        try await Task.detached(priority:.utility) {
            let cache=FileManager.default.temporaryDirectory.appendingPathComponent("Animuse-Series-Share",isDirectory:true)
            return try FilmSeriesPackageReceipt.shareSnapshot(item.url,digest:item.digest,in:cache)
        }.value
    }
}

private struct OriginalSVGDownload:FileDocument {
    static var readableContentTypes:[UTType] { [.svg] }
    let bytes:Data
    init(_ bytes:Data){self.bytes=bytes}
    init(configuration:ReadConfiguration)throws {throw FreeSVGStudio.Problem("此处只导出本机已核实的 SVG 母版。")}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper {FileWrapper(regularFileWithContents:bytes)}
}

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
    @State private var showDirectory = false
    @State private var showTasks = false
    @State private var moreMenuOpen = false
    @State private var moreResumeEpoch: UUID?
    @State private var showTraceGuide = false
    @State private var showCelSheet = false
    @State private var novelWorkbench: NovelWorkbenchDraft?
    @State private var showFilmReview = false
    @State private var showReel = false
    @State private var showFilmSeries = false
    private struct VisualSubmission: Identifiable {
        let id=UUID()
        let draft:String
        let session:UUID
        let document:UUID
        let configuration:UUID
        var studyStyle:String?=nil // nil = original review permission only
        var wardrobePortrait=false // optional final material proof is local only
        var pairedPortrait=false // new, task-bound consent for BOTH detail rows and a three-way composition board
        var autoPortrait=false // only set by the separate, user-confirmed action below
        var inkPreview=false // separate from submitting finished shots for review
    }
    @State private var visualSubmission:VisualSubmission?
    private struct StudyStyleEditor:Identifiable {let id:UUID;let document:String}
    @State private var styleEditor:StudyStyleEditor?
    @State private var styleText=""
    private func styleKey(_ document:String)->String {"animuse.svg.study.style.v1."+document}
    private func storedStudyStyle(_ document:String)->String {UserDefaults.standard.string(forKey:styleKey(document)) ?? ""}
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AnimuseAppearance.storageKey) private var appearance = AnimuseAppearance.system
    @State private var receiptVisible = true
    @State private var movie: AgentMovie?
    @State private var resumeMoviePlayback: UUID?
    @State private var submitting = false
    @State private var submissionCancelling = false
    @State private var submission: Task<Void, Never>?
    @FocusState private var inputFocused: Bool
    @SceneStorage("animuse.chat.canvasFraction") private var canvasFraction = 0.55
    @GestureState private var splitDrag: CGFloat = 0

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
        let scheme = appearance.colorScheme ?? colorScheme
        guard let config = try? PhoneLiveConfig.decode(phoneConfig),
              let hex = config.accentHex else { return Theme.controlTint(scheme) }
        return Theme.monochromeAccent(hex, scheme: scheme)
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
            .allowsHitTesting(!moreMenuOpen)
            .accessibilityHidden(moreMenuOpen)
        }
        .tint(workspaceAccent)
        .background(Theme.workspaceBackdrop.ignoresSafeArea())
        .overlay {
            if moreMenuOpen {
                GeometryReader { geometry in
                    ZStack(alignment: .topTrailing) {
                        Color.black.opacity(0.25)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { closeMoreMenu() }
                            .accessibilityHidden(true)
                        WorkspaceMoreMenu(showTraceGuide: $showTraceGuide, showCelSheet: $showCelSheet,
                                          close: closeMoreMenu, dismissKeyboard: { inputFocused = false },
                                          chatActions: chatActions)
                            .frame(width: min(350, max(1, geometry.size.width - 24)),
                                   height: min(640, max(1, geometry.size.height - 24)))
                            .padding(12)
                    }
                }
                .tint(Theme.controlTint(appearance.colorScheme ?? colorScheme))
            }
        }
    }

    private func openMoreMenu() {
        guard !moreMenuOpen, !sending else { return }
        inputFocused = false
        moreResumeEpoch = vm.isPlaying ? vm.documentEpoch : nil
        vm.pause()
        moreMenuOpen = true
    }

    private func closeMoreMenu() {
        guard moreMenuOpen else { return }
        moreMenuOpen = false
        let resume = moreResumeEpoch == vm.documentEpoch
        moreResumeEpoch = nil
        if resume && scenePhase == .active && !vm.filmAgent.isRunning { vm.play() }
    }

    // A single persistent renderer and composer. Only the proposed sizes
    // change; scrolling a message never moves the split or hides the stage.
    private var workspaceMain: some View {
        GeometryReader { space in
            let handle: CGFloat = min(26, space.size.height)
            let available = max(0, space.size.height - handle)
            let base = boundedCanvasHeight(CGFloat(canvasFraction) * available, available: available)
            let height = boundedCanvasHeight(base + splitDrag, available: available)
            VStack(spacing: 0) {
                ContentView(typing: inputFocused, locked: sending, dismissKeyboard: { inputFocused = false },
                            openMore: openMoreMenu)
                .frame(height: height)
                .clipped()
                splitHandle(height: handle, available: available, base: base)
                SplitChatTranscript(block: { taskChangeBlock }, controls: taskStrip)
                    .environmentObject(vm)
                    .frame(height: max(0, available - height))
                    .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    // On a small keyboard-constrained viewport, scale both minimums down
    // instead of exceeding its bounds. The stored fraction is not changed
    // by transient keyboard or rotation geometry.
    private func boundedCanvasHeight(_ proposed: CGFloat, available: CGFloat) -> CGFloat {
        let minCanvas = min(144, available * 0.40)
        let minChat = min(112, available * 0.45)
        return min(max(proposed, minCanvas), max(minCanvas, available - minChat))
    }

    private func splitHandle(height: CGFloat, available: CGFloat, base: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(Theme.panel.opacity(0.8))
            Rectangle().fill(Theme.stroke).frame(height: 1)
            Capsule().fill(Theme.secondary).frame(width: 42, height: 5)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Theme.card, in: Capsule())
        }
        .frame(height: height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($splitDrag) { value, state, _ in
                state = value.translation.height
            }
            .onEnded { value in
                guard available > 0 else { return }
                canvasFraction = Double(boundedCanvasHeight(base + value.translation.height, available: available) / available)
            })
        .onTapGesture(count: 2) { canvasFraction = 0.55 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("画布与对话分隔条")
        .accessibilityIdentifier("chat.split.handle")
        .accessibilityValue("\(Int((available > 0 ? base / available : 0.55) * 100))% 画布")
        .accessibilityHint("上下拖动调整大小，双击恢复默认比例")
        .accessibilityAdjustableAction { direction in
            guard available > 0 else { return }
            switch direction {
            case .increment:
                canvasFraction = Double(boundedCanvasHeight(base + available * 0.10, available: available) / available)
            case .decrement:
                canvasFraction = Double(boundedCanvasHeight(base - available * 0.10, available: available) / available)
            @unknown default: break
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
        .onChange(of: vm.showChatLog, initial: true) { _, requested in
            // Legacy "history" commands now enlarge the lower pane, not a sheet.
            if requested {
                canvasFraction = 0.36
                vm.showChatLog = false
            }
        }
        .onChange(of: vm.showsToolDrawer) { _, open in
            if open { canvasFraction = max(canvasFraction, 0.74) }
        }
        .onChange(of: vm.activeChatSessionID) { _, _ in
            showReel = false
            vm.portraitComparison=nil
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
            showReel = false
            receiptVisible = vm.filmAgent.isRunning
        }
    }

    private var workspaceFilmEvents: some View {
        workspaceLifecycle
        .onChange(of: vm.filmAgent.isRunning) { _, running in
            if running {
                showReel = false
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
                if vm.filmAgent.isRunning {
                    DiagLog.note("后台制作", "已切到后台，继续当前生成任务（受系统执行时间限制）")
                } else {
                    cancelSubmission()
                    vm.filmDubbingHold = nil
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:AppModel.cloudServicesDidChange)) { notification in
            if (notification.object as? AppModel) !== vm { vm.refreshCloudServices() }
        }
        .onReceive(NotificationCenter.default.publisher(for:AppModel.miMoSettingsDidChange)) { _ in
            vm.filmDubbingHold = nil
        }
        .onChange(of: attachments.filmBasketID) { _, _ in vm.filmDubbingHold = nil }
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
            .sheet(isPresented: $showTraceGuide) { TraceGuideSheet().environmentObject(vm) }
            .sheet(isPresented: $showCelSheet) { CelExposureSheet().environmentObject(vm) }
            .sheet(item: $novelWorkbench) { snapshot in
                NovelWorkbenchSheet(snapshot:snapshot).environmentObject(vm)
            }
            .sheet(isPresented: $showTasks) {
                ChatTaskSheet(block: { taskChangeBlock }, canDiscard: { canBrowseTasks }, create: startTask)
                    .environmentObject(vm)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .fileExporter(isPresented:Binding(get:{vm.freeSVGDownload != nil},set:{if !$0 {vm.freeSVGDownload=nil}}),
                document:vm.freeSVGDownload.map{OriginalSVGDownload($0.data)},contentType:.svg,defaultFilename:"Animuse-Original.svg") { result in
                    if case .success=result {vm.showToast("SVG 母版已保存。")}
                }
            .sheet(item:$vm.portraitComparison) { ticket in
                PortraitFinishComparison(ticket:ticket).environmentObject(vm)
                    .presentationDetents([.large]).presentationDragIndicator(.visible)
            }
            .sheet(item:$vm.artStudioGallery) { sheet in
                conceptGallery(sheet).presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented:$showReel) {
                if let reel=vm.filmAgent.reel,!reel.samples.isEmpty { FilmPreviewSheet(reel:reel) }
            }
            .sheet(isPresented:$showFilmReview) { FilmProductionReviewSheet().environmentObject(vm) }
            .sheet(item:$styleEditor) { studyStylePanel($0) }
            .alert(item:$visualSubmission) { ticket in
                Alert(title:Text(ticket.inkPreview ? "GLM‑5.4 看图改稿预演" : ticket.studyStyle == nil ? "生成并自动审片":"授权本次原画边画边看"),
                      message:Text(visualWarning(ticket)),
                      primaryButton:.default(Text("同意并生成")) { submitReviewedStory(ticket) },
                      secondaryButton:.cancel())
            }
            .sheet(isPresented:$showFilmSeries) { FilmSeriesWorkbench(initialText:vm.chatDraft).environmentObject(vm) }
            .sheet(isPresented: $showDirectory) {
                StudioDirectorySheet(draft:$vm.chatDraft).environmentObject(vm)
            }
            .sheet(item: $movie, onDismiss: movieClosed) { movie in
                AgentMoviePlayer(url: movie.url)
            }
    }

    private func preparePortraitTicket(paired:Bool,wardrobe:Bool=false) {
        prepareMenuAction()
        guard let doc=vm.docID else {return}
        let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
        let text:String
        switch ArtStudio.Command.parse(raw) {
        case .resume?:text=raw
        case let .start(.actor,b)?,let .staged(.actor,b)?:text="精制人物原画："+b
        case nil:guard !raw.isEmpty else {return};text="精制人物原画："+raw
        default:vm.showToast("请填人物创作描述，或用「继续原画」续作同一自动稿。",error:true);return
        }
        var style=storedStudyStyle(doc)
        if case .resume?=ArtStudio.Command.parse(text),let f=try? ArtDraftFile(document:doc,task:vm.activeChatSessionID),
           let d=try? f.load(),d.automaticPortrait != nil,let previous=d.study?.style {style=previous}
        vm.chatDraft=text
        visualSubmission=VisualSubmission(draft:text,session:vm.activeChatSessionID,document:vm.documentEpoch,configuration:vm.filmConfigurationID,studyStyle:style,wardrobePortrait:wardrobe,pairedPortrait:paired,autoPortrait:true)
    }
    private var hasInkPreview:Bool {
        let selected=vm.cloudModel.trimmingCharacters(in:.whitespacesAndNewlines)
        let model=selected.isEmpty ? (CloudWire.pickModel(vm.detectedModels) ?? "") : selected
        return CloudWire.GLM54Messages.matches(vm.cloudProvider,vm.cloudBaseURL,model)
    }

    private var inkReviewScope:String {
        "每次原画回看请求最多 1 张缩略图，长边不超过 480 像素，可拼入多稿或局部。线稿、上色、精描、选稿和动作检查会分次发送，含人物、布景、道具及接触姿态。整项任务的张数随镜头、角色及返修次数变化，可能超过 20 张。首次答复截断或未通过校验，整份重试可重发原图一次。每次请求都可能计费。"
    }

    private func visualWarning(_ ticket:VisualSubmission)->String {
        if ticket.inkPreview {
            return "本次向当前 GLM‑5.4 发送小说及按它的指令新画的缩略图，供它看图、改稿和选稿。"+inkReviewScope+"不发已有画布、附件或整片审片帧。只预演，不导出视频。"
        }
        if ticket.pairedPortrait {
            let wardrobe=ticket.wardrobePortrait ? "另在同一次文字构图中制定全身服装材质与光色。全身配色方案在本机渲染：可切换原版和候选自行选择，候选全图和材质局部不会发送，也没有新增调用。":""
            return wardrobe+"一键三遍人物：选主焦和不同部件的配焦。模型可看本任务绘制中的整图＋局部；最终可看底稿／只改主焦／主次合画三幅并排，以及两处修前／修后原尺寸局部拼板和局部色调变化摘要。共同设计一次、对照一次，合用原预算，不单独为第二处增加调用。绘制中最多3次发图、审片最多3次，每次至多两张、每张≤768 KiB；结构与美术合计最多2次修正。只用本任务生成的矢量和画面，不发相册、手改画布或其他工程。可能计费。工程画风："+((ticket.studyStyle ?? "").isEmpty ? "未设定":(ticket.studyStyle ?? ""))
        }
        if ticket.autoPortrait {
            return "将本次原创人物做原生三遍绘制。模型可看正在绘制的整图及局部，选出最多两个候选，最多取一处精描。为最终选择，可发送本次底稿与候选的并排整图和一对同位置局部。共享原生上限：绘制中最多3次发图、审片最多3次，每次至多两张；结构和美术合计最多2次修正。只用本任务生成的矢量和画面，不发相册、手工画布或其他工程。可能计费。工程画风："+((ticket.studyStyle ?? "").isEmpty ? "未设定":(ticket.studyStyle ?? ""))
        }
        if let style=ticket.studyStyle {
            let cmd=ArtStudio.Command.parse(DirectorVisualConsent.split(ticket.draft).story)
            if cmd?.cameraMove != nil {return "从本任务已发布的原创空间母版读取布局、设计文字和本机实测材质；不发送源图、手工画布或附件。按所选机位重新投影已有场景，另画一个新工程。新作绘制中最多3次、复检最多3次各发新合成＋局部；至多2轮逐笔返修，可能额外计费。此次发送的母版画风："+(style.isEmpty ? "无":style)}
            if ArtStudio.canStudy(cmd) {
                return "仅当前任务模型新画的原生母版，不发当前画布、相册、附件、手工稿或转面来源。三遍绘制中最多3次随作画请求发一张合成和一张原尺寸局部；完稿最多3次全图＋局部复核、2轮指定窗口逐笔修型（每轮选笔＋改笔），可能额外计费。续作需重新同意相同画风。发送的工程画风文字："+(style.isEmpty ? "无":style)
            }
            return "仅本任务的模型原创合成稿，不含当前画布、相册、手工改稿和附件。绘制中最多3次发送合成预览及局部；完稿最多3次发送合成预览，返修复检可带局部。最多两轮局部返修，可能额外计费。续作须保持开稿时的约定；本次同意的工程画风文字："+(style.isEmpty ? "无":style)
        }
        if case .portraitFinish?=ArtStudio.Command.parse(DirectorVisualConsent.split(ticket.draft).story) {return "精描设计只发送本任务原创矢量和文字。本次额外审片发送候选新作全图和一个指定局部，不发送修前对照图；审片不通过不再补画。可能额外计费。"}
        return FreeSVGStudio.Command.parse(DirectorVisualConsent.split(ticket.draft).story) != nil ? "本次新创作可向所选模型发送一张新作缩略图；组级修稿只发新画的那一组，不发原整图、附件或手工画布。未通过可局部重画一次，再发送一张复检。可能额外计费。" : ArtStudio.Command.parse(DirectorVisualConsent.split(ticket.draft).story) != nil ? "只向当前模型发送本次新作的全图预览及最多两张原尺寸局部；角色转面只审新角度，不发送源图。不发旧画布、附件或手工改稿。最多局部返修一次并复检，可能额外计费。" : "本次短片将向当前云端模型发送故事和原创渲染画面，每镜每轮最多 3 张。使用智谱 GLM‑5.4 时还可在绘制中回看本次新画的原画，\(inkReviewScope)不会发送附件或已有工程素材。必要时会返修并复检，含对白时还会抽查口型。可能产生额外费用。"
    }
    private func studyStylePanel(_ target:StudyStyleEditor)->some View {
        VStack(alignment:.leading,spacing:16) {
            Text("本工程的原画画风约定").font(.headline)
            Text("例如：外轮廓收锋，暗部只用两级；人物近黑、背景灰蓝；旧车票是唯一暖色。只存在本机。仅在另行确认「边画边看」时发给当前模型，普通原画不使用。留空可清除。").font(.footnote)
            TextEditor(text:$styleText).frame(minHeight:100)
            Button("保存到本工程") {
                guard vm.documentEpoch==target.id,vm.docID==target.document else {styleEditor=nil;return}
                let value=styleText.trimmingCharacters(in:.whitespacesAndNewlines)
                guard value.isEmpty || FreeSVGStudio.clean(value,bytes:1200) else {vm.showToast("请使用不含换行的简短文字，最多1200字节。",error:true);return}
                if value.isEmpty {UserDefaults.standard.removeObject(forKey:styleKey(target.document))}
                else {UserDefaults.standard.set(value,forKey:styleKey(target.document))}
                styleEditor=nil
            }
            Button("取消") {styleEditor=nil}
        }.padding()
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
        closeMoreMenu()
        inputFocused = false
        cancelVoice()
    }

    /// Tapping a film action expresses delivery intent. Ordinary Send remains
    /// available for questions and edits. A long draft opens a local outline,
    /// never a paid multi-episode queue without a second explicit action.
    private func submitStory(preview:Bool) {
        guard canSubmit, !submitting else { return }
        let raw = vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        prepareMenuAction()
        let request = preview ? ChatStoryAction.novelPreview(raw) : ChatStoryAction.movie(raw)
        if attachments.isEmpty && ChatStoryAction.offerSeries(raw,request:request) {
            showFilmSeries = true
            return
        }
        vm.chatDraft = request
        sendFromComposer(request)
    }

    private func submitStyledMovie(_ style:FilmAgentStory.FilmStyle) {
        guard scenePhase == .active,canSubmit,!submitting,attachments.isEmpty,!attachments.isBusy,
              vm.effectivePlannerKind == .cloud else { return }
        prepareMenuAction()
        let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let request=ChatStoryAction.styledMovie(raw,style:style) else {
            if ChatStoryAction.offerSeries(raw,request:ChatStoryAction.movie(raw)) {
                showFilmSeries=true
            } else {
                vm.showToast("画风直出适用于单段云端剧情。请检查预演、仅本机、审片和沿用角色等设置。",error:true)
            }
            return
        }
        vm.chatDraft=request
        sendFromComposer(request,styleConfiguration:vm.filmConfigurationID)
    }

    private func conceptGallery(_ sheet:ArtStudio.Gallery)->some View {
        let current=vm.documentEpoch==sheet.document && vm.activeChatSessionID==sheet.task && vm.filmConfigurationID==sheet.modelConfig
        return ScrollView {
            if current {
                VStack(alignment:.leading,spacing:12) {
                    Text("先选构图，再精描").font(.title3.bold())
                    Text("这两张是本机从模型实际画的矢量笔迹渲染的小稿，不是成品。选中后还要发送定稿指令。").font(.caption)
                    ForEach([ArtStudio.Option.A,.B],id:\.rawValue) { option in
                        let left=option == .A
                        if let img=UIImage(data:left ? sheet.left:sheet.right) {
                            Image(uiImage:img).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:300)
                                .accessibilityLabel("构图 "+option.rawValue)
                        }
                        Text(option.rawValue+" · "+(left ? sheet.a:sheet.b)).font(.callout)
                        Button("选 "+option.rawValue+"，准备三遍精描") {
                            guard vm.documentEpoch==sheet.document,vm.activeChatSessionID==sheet.task,vm.filmConfigurationID==sheet.modelConfig else{return}
                            vm.chatDraft="原画定稿："+option.rawValue+"："+sheet.id.uuidString;vm.artStudioGallery=nil
                        }.buttonStyle(.bordered)
                    }
                }.padding()
            } else {Text("任务或模型配置已变更，请在原任务重看小稿。").padding()}
        }
    }
    private func submitReviewedStory(_ ticket:VisualSubmission) {
        guard scenePhase == .active,canSubmit,!submitting,attachments.isEmpty,
              ticket.session==vm.activeChatSessionID,ticket.document==vm.documentEpoch,
              ticket.draft==vm.chatDraft,ticket.configuration==vm.filmConfigurationID,
              vm.effectivePlannerKind == .cloud else {
            vm.showToast("草稿、附件或模型已变化，未发送。",error:true)
            return
        }
        if ticket.inkPreview {
            guard hasInkPreview,!attachments.isBusy,let request=ChatStoryAction.inkPreview(ticket.draft) else {
                vm.showToast("请使用智谱 GLM‑5.4 预设，粘贴单部新小说正文，不附素材或其他制作指令。",error:true)
                return
            }
            sendFromComposer(request,inkPreviewConfiguration:ticket.configuration)
            return
        }
        let art=DirectorVisualConsent.split(ticket.draft)
        if (ArtStudio.Command.parse(art.story).map{$0 != .invalid} ?? false) || (FreeSVGStudio.Command.parse(art.story).map{$0 != .invalid} ?? false) {
            sendFromComposer(art.story+"\n"+DirectorVisualConsent.marker,reviewConfiguration:ticket.configuration,studyStyle:ticket.studyStyle,autoPortrait:ticket.autoPortrait,pairedPortrait:ticket.pairedPortrait,wardrobePortrait:ticket.wardrobePortrait)
            return
        }
        guard let request=ChatStoryAction.reviewedMovie(ticket.draft) else {
            vm.showToast("自动审片适用于单部云端原创短片。请检查原稿长度、本机限制和预演选项。",error:true)
            return
        }
        // Keep the permission line out of the editable draft on cancellation.
        sendFromComposer(request,reviewConfiguration:ticket.configuration)
    }

    /// Both layouts use the same draft, attachment and consent checks.
    /// Keep the menu fallback for a collapsed composer or an imported cast.
    @ViewBuilder private func storyButtons(inMenu:Bool) -> some View {
        let generate = Button { submitStory(preview:false) } label: {
            Label("生成动画",systemImage:"movieclapper.fill")
        }
        .accessibilityIdentifier(inMenu ? "chat.storyMovie" : "chat.story.quickMovie")
        .disabled(!canSubmit || submitting)
        if inMenu { generate } else { generate.buttonStyle(.borderedProminent) }
        if vm.effectivePlannerKind == .cloud,attachments.isEmpty,!attachments.isBusy {
            Menu {
                Section("选择后立即生成，云端文本模型可能多次计费") {
                    ForEach(FilmAgentStory.FilmStyle.allCases,id:\.rawValue) { style in
                        Button(style.rawValue) { submitStyledMovie(style) }
                    }
                }
            } label: { Label("画风直出",systemImage:"paintbrush.pointed.fill") }
            .accessibilityIdentifier(inMenu ? "chat.story.styledMovie" : "chat.story.quickStyle")
            .accessibilityHint("选择画风后直接生成动画。引擎在本机绘制，使用云端文本模型。")
            .disabled(!canSubmit || submitting || vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
        Button { submitStory(preview:true) } label: {
            Label("先看分镜",systemImage:"play.rectangle")
        }
        .accessibilityIdentifier(inMenu ? "chat.novelPreview" : "chat.story.quickPreview")
        .accessibilityHint("预演使用配置的模型，可在同一会话继续成片。")
        .disabled(!canSubmit || submitting)
        if vm.effectivePlannerKind == .cloud && attachments.isEmpty &&
            vm.chatDraft.utf8.count <= FilmAgentStory.NovelEditPlan.byteLimit {
            if inMenu,hasInkPreview {
                Button {
                    prepareMenuAction()
                    visualSubmission=VisualSubmission(draft:vm.chatDraft,session:vm.activeChatSessionID,
                        document:vm.documentEpoch,configuration:vm.filmConfigurationID,inkPreview:true)
                } label: {
                    Label("看图改稿预演",systemImage:"pencil.and.outline")
                }
                .accessibilityIdentifier("chat.story.inkPreview")
                .accessibilityHint("确认后让 GLM‑5.4 检查本次新绘原画，只生成预演")
                .disabled(!canSubmit || submitting || attachments.isBusy)
            }
            Button {
                prepareMenuAction()
                visualSubmission=VisualSubmission(draft:vm.chatDraft,session:vm.activeChatSessionID,
                    document:vm.documentEpoch,configuration:vm.filmConfigurationID)
            } label: {
                if inMenu {
                    Label("生成并自动审片",systemImage:"checkmark.rectangle.stack")
                } else {
                    Image(systemName:"checkmark.rectangle.stack").frame(minWidth:32,minHeight:32)
                }
            }
            .accessibilityIdentifier(inMenu ? "chat.story.reviewedMovie" : "chat.story.quickReview")
            .accessibilityLabel("生成并自动审片")
            .accessibilityHint("确认后向当前云端模型发送原创画面，可能额外计费")
            .disabled(!canSubmit || submitting)
        }
    }

    @ViewBuilder private var chatActions: some View {
        let dubbing = vm.filmDubbingOffer(basketID:attachments.filmBasketID)
        if !receiptVisible, dubbing != nil || vm.filmDrawingOffer(basketID:attachments.filmBasketID) != nil {
            Button {
                prepareMenuAction()
                receiptVisible = true
            } label: {
                Label(dubbing == nil ? "查看续画进度" : "查看续配进度", systemImage:"arrow.clockwise")
            }
            .accessibilityIdentifier("chat.agent.showRetry")
        }
        Button { prepareMenuAction(); vm.openSettings() } label: {
            Label("设置", systemImage: "gearshape")
        }.accessibilityIdentifier("chat.gearshape")
        Button { prepareMenuAction(); vm.showChatLog = true } label: {
            Label("放大对话区", systemImage:"bubble.left.and.bubble.right")
        }.accessibilityIdentifier("chat.history")
        Menu {
            if !vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                storyButtons(inMenu:true)
            }
            Button {
                prepareMenuAction()
                novelWorkbench = NovelWorkbenchDraft(draft:vm.chatDraft,session:vm.activeChatSessionID,document:vm.documentEpoch)
            } label: { Label("编辑小说分镜",systemImage:"rectangle.split.3x1") }
            .accessibilityIdentifier("chat.novelWorkbench")
            .disabled(!canSubmit || vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Button {
                prepareMenuAction()
                showFilmSeries = true
            } label: { Label("长篇自动分集",systemImage:"rectangle.stack") }
            .disabled(!canSubmit || !attachments.isEmpty)
            if let reel=vm.filmAgent.reel,!vm.filmAgent.isRunning {
                Button {
                    prepareMenuAction()
                    showReel=true
                } label: { Label("回看预演 · \(reel.shots) 镜",systemImage:"film.stack") }
                .accessibilityIdentifier("chat.replayPreview")
            }
            if vm.hasSavedFilmProgress {
                Button {
                    prepareMenuAction()
                    Task { await vm.continueSavedFilm() }
                } label: { Label("继续上次成片",systemImage:"arrow.clockwise") }
                .disabled(!canSubmit || !attachments.isEmpty)
            }
            if vm.project.productionSource != nil {
                Button {
                    prepareMenuAction()
                    showFilmReview = true
                } label: { Label("审阅与修正镜头",systemImage:"checkmark.rectangle.stack") }
                .disabled(sending || vm.exportTask != nil)
            }
            Menu {
                Button("随故事设定") {
                    prepareMenuAction()
                    let text = ChatStoryAction.movie(vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines))
                    vm.chatDraft = FilmAgentStory.addingProductionControl(FilmAgentStory.originalArtMarker,to:text)
                }
                ForEach(FilmAgentStory.FilmStyle.allCases,id:\.rawValue) { style in
                    Button(style.rawValue) {
                        prepareMenuAction()
                        let text = ChatStoryAction.movie(vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines))
                        vm.chatDraft = FilmAgentStory.addingProductionControl(style.marker,to:text)
                    }
                }
            } label: { Label("原画精制 · 从零绘制",systemImage:"paintpalette") }
            .disabled(!canSubmit || !attachments.isEmpty || vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Menu {
                Section("为每位角色补齐正背面，增加文本模型用量") {
                    ForEach(FilmAgentStory.FilmStyle.allCases,id:\.rawValue) { style in
                        Button(style.rawValue) {
                            prepareMenuAction()
                            let text = ChatStoryAction.movie(vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines))
                            let styled = FilmAgentStory.addingProductionControl(style.marker,to:text)
                            vm.chatDraft = FilmAgentStory.addingProductionControl(FilmAgentStory.turnaroundMarker,to:styled)
                        }
                    }
                }
            } label: { Label("矢量三视图 · 引擎绘制",systemImage:"rectangle.split.3x1") }
            .accessibilityIdentifier("chat.vectorTurnaround")
            .disabled(!canSubmit || !attachments.isEmpty || vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Button {
                prepareMenuAction()
                let text = ChatStoryAction.movie(vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines))
                vm.chatDraft = FilmAgentStory.addingProductionControl(FilmAgentStory.reuseCastMarker,to:text)
            } label: { Label("沿用本任务角色",systemImage:"person.2") }
            .disabled(!canSubmit || vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        } label: { Label("成片",systemImage:"movieclapper") }
        Menu {
            ForEach([ArtStudio.Kind.actor,.environment],id:\.self) { kind in
                Button(kind.title) {
                    prepareMenuAction()
                    let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !raw.hasPrefix(kind.title+"：") { vm.chatDraft=kind.title+"："+raw }
                }
            }
            Menu("自由 SVG 原画（独立母版）") {
                Button("准备复杂姿势原画（双侧/遮挡）") {
                    prepareMenuAction();let current=vm.chatDraft
                    switch FreeSVGStudio.Command.parse(current) {
                    case let .figure(brief)?,let .start(.portrait?,brief)?:vm.chatDraft="SVG复杂姿势原画："+brief
                    case .complexPose?:break
                    default:vm.chatDraft="SVG复杂姿势原画："+current
                    }
                }
                Button("准备人物结构原画指令") {
                    prepareMenuAction()
                    let current=vm.chatDraft
                    if case let .start(.portrait?,brief)?=FreeSVGStudio.Command.parse(current) {vm.chatDraft="SVG人物结构原画："+brief}
                    else if !current.hasPrefix("SVG人物结构原画：") {vm.chatDraft="SVG人物结构原画："+current}
                }
                Button("自由人物原画") {prepareMenuAction();if !vm.chatDraft.hasPrefix("SVG人物原画："){vm.chatDraft="SVG人物原画："+vm.chatDraft}}
                Button("自由环境原画") {prepareMenuAction();if !vm.chatDraft.hasPrefix("SVG环境原画："){vm.chatDraft="SVG环境原画："+vm.chatDraft}}
                Button("编辑本工程画风约定（仅本机）") {
                    prepareMenuAction();guard let id=vm.docID else {return}
                    styleText=storedStudyStyle(id);styleEditor=StudyStyleEditor(id:vm.documentEpoch,document:id)
                }
                Button("边画边看并精修（单独授权）") {
                    prepareMenuAction();guard let id=vm.docID else {return}
                    visualSubmission=VisualSubmission(draft:vm.chatDraft,session:vm.activeChatSessionID,document:vm.documentEpoch,configuration:vm.filmConfigurationID,studyStyle:storedStudyStyle(id))
                }.disabled(!FreeSVGStudio.canStudy(DirectorVisualConsent.split(vm.chatDraft).story) || vm.effectivePlannerKind != .cloud)
                Button("继续 SVG 草稿") {prepareMenuAction();vm.chatDraft="继续SVG原画"}
                Button("仅重绘一个语义组") {prepareMenuAction();vm.chatDraft="SVG修稿：组ID："+vm.chatDraft}
                Button("导出已发布的 SVG 母版") {prepareMenuAction();vm.chatDraft="导出SVG母版"}
            }
            Menu("先看两张构图小稿") {
                ForEach([ArtStudio.Kind.actor,.environment],id:\.self) { kind in
                    Button(kind == .actor ? "人物比稿":"环境比稿") {
                        prepareMenuAction();let prefix=kind == .actor ? "人物比稿：":"环境比稿："
                        let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                        if case .ideas(_,let brief)?=ArtStudio.Command.parse(raw) {vm.chatDraft=prefix+brief}
                        else if case .start(_,let brief)?=ArtStudio.Command.parse(raw) {vm.chatDraft=prefix+brief}
                        else {vm.chatDraft=prefix+raw}
                    }
                }
                Button("重看本任务的小稿（不请求模型）") {prepareMenuAction();vm.chatDraft="重看原画小稿"}
            }
            Menu("角色转面（在已完成人物工程中）") {
                ForEach(ArtTurn.Angle.allCases,id:\.self) { from in
                    Menu("当前："+from.label) {
                        ForEach(ArtTurn.Angle.allCases.filter{$0 != from},id:\.self) { to in
                            Button("另画"+to.label+"（三遍）") {prepareMenuAction();vm.chatDraft="角色转面："+from.label+"→"+to.label}
                        }
                    }
                }
            }
            Button("登记已发布原画为动画素材（仅本机）") {
                prepareMenuAction();guard let doc=vm.docID else {return}
                do {
                    let h=try StudioMotionShelf.register(document:doc,task:vm.activeChatSessionID)
                    vm.showToast("已登记「"+h.title+"」。在另一动画工程点 ＋ → 本机分层原画。")
                } catch {vm.showToast("未能登记：" + error.localizedDescription,error:true)}
            }
            Menu("三遍精制（每部件 3 次模型绘制）") {
                Menu("湖山母版另存时段光色（仅本机）") {
                    ForEach(ArtStudio.Lake.Hour.allCases,id:\.self) { hour in
                        Button("另存"+hour.title+"版（不调用模型）") {
                            prepareMenuAction();Task {await vm.copyLakeColorScript(hour)}
                        }
                    }
                }
                Button("准备风纹湖山（波纹倒影、岩纹和树冠柔光）") {
                    prepareMenuAction();let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                    switch ArtStudio.Command.parse(raw) {
                    case let .lake(brief)?,let .staged(.environment,brief)?,let .start(.environment,brief)?:vm.chatDraft="风纹湖山原画："+brief
                    case .windLake?:break
                    default:vm.chatDraft="风纹湖山原画："+raw
                    }
                }
                Button("准备湖山原画（三层地貌与静水倒影）") {
                    prepareMenuAction();let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                    switch ArtStudio.Command.parse(raw) {
                    case let .windLake(brief)?,let .staged(.environment,brief)?,let .start(.environment,brief)?:vm.chatDraft="湖山原画："+brief
                    case .lake?:break
                    default:vm.chatDraft="湖山原画："+raw
                    }
                }
                Menu("建筑街景 · 空间母版与机位") {
                    Button("准备建筑空间原画") {
                        prepareMenuAction();let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                        switch ArtStudio.Command.parse(raw) {
                        case let .staged(.environment,brief)?,let .start(.environment,brief)?:vm.chatDraft="建筑空间原画："+brief
                        case .street?:break
                        default:vm.chatDraft="建筑空间原画："+raw
                        }
                    }
                    Button("准备光影建筑原画（双雨篷）") {
                        prepareMenuAction();let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                        switch ArtStudio.Command.parse(raw) {
                        case let .street(brief)?,let .staged(.environment,brief)?,let .start(.environment,brief)?:vm.chatDraft="光影建筑原画："+brief
                        case .litStreet?:break
                        default:vm.chatDraft="光影建筑原画："+raw
                        }
                    }
                    Button("另画斜俯机位（升高并回望）") {prepareMenuAction();vm.chatDraft="环境换机位：斜俯"}
                    Button("另画斜仰机位（降低并仰看）") {prepareMenuAction();vm.chatDraft="环境换机位：斜仰"}
                    Button("从已发布母版左移 0.8 米") {prepareMenuAction();vm.chatDraft="环境换机位：左移"}
                    Button("从已发布母版右移 0.8 米") {prepareMenuAction();vm.chatDraft="环境换机位：右移"}
                }
                Button("编辑工程画风（仅本机）") {
                    prepareMenuAction();guard let id=vm.docID else {return}
                    styleText=storedStudyStyle(id);styleEditor=StudyStyleEditor(id:vm.documentEpoch,document:id)
                }
                Button("原生边画边看并精修（单独授权）") {
                    prepareMenuAction();guard let id=vm.docID else {return}
                    var style=storedStudyStyle(id)
                    if ArtStudio.Command.parse(DirectorVisualConsent.split(vm.chatDraft).story)?.cameraMove != nil,
                       let file=try? ArtDraftFile(document:id,task:vm.activeChatSessionID),let source=try? file.load(),source.publishedHandle==id,source.alternate==nil,source.plan.street != nil,let pinned=source.study?.style {style=pinned}
                    visualSubmission=VisualSubmission(draft:vm.chatDraft,session:vm.activeChatSessionID,document:vm.documentEpoch,configuration:vm.filmConfigurationID,studyStyle:style)
                }.disabled(!ArtStudio.canStudy(ArtStudio.Command.parse(DirectorVisualConsent.split(vm.chatDraft).story)) || vm.effectivePlannerKind != .cloud)
                Button("准备带单侧衣装标记的人物原画") {
                    prepareMenuAction()
                    let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                    guard !raw.contains("identity-mark") else {return}
                    let brief:String
                    switch ArtStudio.Command.parse(raw) {
                    case let .start(.actor,text)?,let .staged(.actor,text)?:brief=text
                    default:brief=raw
                    }
                    vm.chatDraft="精制人物原画："+brief+"；正面或三分之四可见躯干，任选一侧衣装设计剧情相关的小标记。标记独立分件 ID 必须为 identity-mark，压在有明显色差的主衣料上，不跨中线，不被其他层盖住。"
                }
                ForEach([ArtStudio.Kind.actor,.environment],id:\.self) { kind in
                    Button("精制"+kind.title) {
                        prepareMenuAction()
                        let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                        if case .start(_,let brief)?=ArtStudio.Command.parse(raw) { vm.chatDraft="精制"+kind.title+"："+brief }
                        else if case .staged(_,let brief)?=ArtStudio.Command.parse(raw) { vm.chatDraft="精制"+kind.title+"："+brief }
                        else { vm.chatDraft="精制"+kind.title+"："+raw }
                    }
                }
            }
            Button("一键三遍人物＋自动选焦精描（单独授权）") {preparePortraitTicket(paired:false)}.disabled(vm.effectivePlannerKind != .cloud || vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
            Button("一键三遍人物＋主次双焦合画（单独授权）") {preparePortraitTicket(paired:true)}.disabled(vm.effectivePlannerKind != .cloud || vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
            Button("一键全身人物＋服装材质与统一光色（本机选版）") {preparePortraitTicket(paired:true,wardrobe:true)}.disabled(vm.effectivePlannerKind != .cloud || vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
            Button("重看此人物全身材质比稿（仅本机）") {prepareMenuAction();Task {await vm.showWardrobeStudy()}}
            Button("另存此人物自动精描前的三遍底稿（仅本机）") {
                prepareMenuAction();vm.copyAutomaticPortraitBase()
            }
            Button("人物近景精描（部件＋画面位置）") {
                prepareMenuAction()
                let raw=vm.chatDraft.trimmingCharacters(in:.whitespacesAndNewlines)
                let slot=vm.selectedLayer?.tags.first(where:{$0.hasPrefix("art-part:")}).map{String($0.dropFirst(9))}
                vm.chatDraft="人物精描："+(slot ?? "部件ID")+"：50,35："+raw
            }
            Button("逐笔修型（选择后改笔，保留其余线稿）") {
                prepareMenuAction();vm.chatDraft="原画修型：部件ID："+vm.chatDraft
            }
            Button("继续本任务的原画草稿") { prepareMenuAction(); vm.chatDraft="继续原画" }
            Button("审片并生成独立原画") {
                prepareMenuAction()
                visualSubmission=VisualSubmission(draft:vm.chatDraft,session:vm.activeChatSessionID,
                    document:vm.documentEpoch,configuration:vm.filmConfigurationID)
            }.disabled((ArtStudio.Command.parse(DirectorVisualConsent.split(vm.chatDraft).story) == nil && FreeSVGStudio.Command.parse(DirectorVisualConsent.split(vm.chatDraft).story)==nil) || vm.effectivePlannerKind != .cloud)
        } label: { Label("独立原画",systemImage:"paintpalette") }
        .disabled(!canSubmit || !attachments.isEmpty)
        Menu {
            StudioDirectoryButton(draft:$vm.chatDraft) {
                prepareMenuAction()
                showDirectory = true
            }
            Button {
                prepareMenuAction()
                vm.chatDirector = DirectorDraftPrivacy.manualRequest(vm.chatDraft)
            } label: { Label("手动选角与机位",systemImage:"slider.horizontal.3") }
            .disabled(sending || vm.isRecording || vm.exportTask != nil || !attachments.isEmpty)
        } label: { Label("专业编辑",systemImage:"wrench.and.screwdriver") }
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
        HStack(spacing: 8) {
            taskPicker(compact: false)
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
    }

    private func bottomBar(height: CGFloat) -> some View {
        let compact = height < 500 || inputFocused || vm.showsToolDrawer
        let compressed = height < 225
        return VStack(spacing: compact ? 4 : 8) {
            feedback(compact: compact, compressed: compressed)
            if !attachments.isEmpty || attachments.isBusy {
                ChatAttachmentStrip(draft: attachments)
                    .disabled(vm.filmAgent.isRunning)
            }
            if !compressed, !sending, inputFocused, vm.effectivePlannerKind == .cloud {
                Text("Agent 在本机运行。外接模型可参考本任务近期创作请求；短片可能发送角色描述，多次调用可能计费。")
                    .font(.caption2).foregroundStyle(Theme.secondary).padding(.horizontal, 8)
                    .accessibilityIdentifier("chat.agent.cloudNotice")
            }
            if !compressed, !sending, !vm.showsToolDrawer, attachments.isEmpty,
               ChatStoryAction.isProse(vm.chatDraft) {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:8) {
                        if vm.chatDraft.utf8.count > FilmAgentStory.NovelEditPlan.byteLimit {
                            Button {
                                prepareMenuAction()
                                showFilmSeries = true
                            } label: { Label("本机分集预览",systemImage:"rectangle.stack") }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("chat.story.quickSeries")
                            .disabled(!canSubmit || submitting)
                        } else {
                            storyButtons(inMenu:false)
                        }
                    }
                    .font(.subheadline).buttonStyle(.bordered)
                }
            }
            if !vm.filmAgent.isRunning || !compressed {
                ChatModelControls()
                    .disabled(submitting || sending)
                composer(lineLimit: compressed ? 1 : compact ? 3 : 6, compact: false)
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
        let hasResult=film.outputURL != nil || film.failure != nil || film.reel != nil
        if film.isRunning || (receiptVisible && !inputFocused && hasResult) {
            let offer = vm.filmDrawingOffer(basketID:attachments.filmBasketID)
            AgentFilmCard(compact:compact, playMovie:playMovie, dismiss:{ receiptVisible = false },
                          review:{ showFilmReview = true },openReel:{ showReel = true },
                          emptyBasket:attachments.isEmpty,
                          offer:offer, dubbing:vm.filmDubbingOffer(basketID:attachments.filmBasketID),
                          canResume:canSubmit && !submitting && !vm.portableMediaBusy && !vm.baking,
                          resume:{ id in sendFromComposer(vm.chatDraft,continuing:id) },
                          resumeDubbing:{ id in sendFromComposer(vm.chatDraft,resumingDubbing:id) })
        } else if let progress = vm.exportProgress {
            HStack(spacing: 12) {
                Text("正在导出").font(.footnote)
                ProgressView(value: progress).accessibilityLabel("导出进度")
                Button { vm.cancelExport() } label: { chatIcon("xmark.circle") }
                    .accessibilityLabel("取消导出").accessibilityIdentifier("chat.xmark.circle")
            }
            .padding(.leading, 14).animuseGlass()
        } else if submitting || vm.chatBusy || vm.isPlanning {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(submissionCancelling ? "正在停止…" : (vm.chatBusy || vm.isPlanning ? "正在处理请求…" : "正在提交指令…"))
                    .font(.footnote).foregroundStyle(Theme.text)
                    .accessibilityIdentifier("chat.request.status")
                if submission != nil {
                    Button("取消", action: cancelSubmission)
                        .font(.footnote).frame(minWidth:44,minHeight:44)
                        .disabled(submissionCancelling)
                        .accessibilityIdentifier("chat.request.cancel")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .animuseGlass()
        } else if let toast = vm.toast, !compressed {
            ToastView(text: toast, error: vm.toastIsError)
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
                .disabled(submitting || sending)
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
                    .foregroundStyle(Theme.onAccent)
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

    // MARK: Voice

    private var voiceObscured: Bool {
        vm.pendingStudioReview != nil || vm.pendingStudioHandoff != nil || vm.showChatSettings ||
        showTasks || vm.showChatProjects || vm.showDiagLog || vm.showOnboarding ||
        vm.chatDirector != nil || vm.editorDirector != nil || vm.deskOpen || vm.filmAgent.isRunning ||
        attachments.isPresenting || showDirectory || showReel || showFilmReview || showFilmSeries || movie != nil || vm.showsToolDrawer
    }

    private func cancelVoice() {
        resumeVoicePlayback = nil
        if voice.isPreparing || voice.isListening || voice.isFinishing { voice.cancel() }
        voice.clearError()
    }

    private func resumeVoiceIfNeeded() {
        defer { resumeVoicePlayback = nil }
        guard resumeVoicePlayback == vm.documentEpoch, scenePhase == .active,
              !voiceObscured, !vm.isPlaying else { return }
        vm.play()
    }

    private func sendFromComposer(_ text: String, continuing: UUID? = nil, resumingDubbing: UUID? = nil, reviewConfiguration: UUID? = nil, inkPreviewConfiguration:UUID?=nil, styleConfiguration:UUID?=nil, studyStyle:String?=nil,autoPortrait:Bool=false,pairedPortrait:Bool=false,wardrobePortrait:Bool=false) {
        guard !submitting, !showTasks, canSubmit,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty else { return }
        closeMoreMenu()
        let epoch = vm.documentEpoch, session = vm.activeChatSessionID, draft = vm.chatDraft
        let revision = vm.revision, resumePlayback = vm.isPlaying
        let media = attachments.items.map(\.id)
        let immediate = ImmediateEditorCommand.parse(text, previous: vm.chatMessages)
        let ticket = String(UUID().uuidString.prefix(8))
        let started = ProcessInfo.processInfo.systemUptime
        submitting = true
        submissionCancelling = false
        DiagLog.note("提交", "\(ticket) 已接收 · \(text.count) 字 · 附件=\(media.count)")
        // Freeze playback-driven redraws before keyboard/audio work. Do not
        // stop an active film/export (canSubmit already rejects a running film).
        if resumePlayback { vm.pause() }
        inputFocused = false
        cancelVoice()
        if continuing == nil && resumingDubbing == nil { receiptVisible = false }
        submission = Task { @MainActor in
            defer {
                if Task.isCancelled, media.isEmpty, vm.documentEpoch == epoch,
                   vm.activeChatSessionID == session, vm.chatDraft.isEmpty {
                    vm.chatDraft = draft.isEmpty ? text : draft
                }
                submission = nil
                submitting = false
                submissionCancelling = false
                if resumePlayback && immediate != .pause && immediate != .clearCanvas &&
                    vm.documentEpoch == epoch && vm.revision == revision &&
                    vm.activeChatSessionID == session && scenePhase == .active &&
                    vm.pendingStudioReview == nil && vm.pendingStudioHandoff == nil &&
                    vm.chatDirector == nil && vm.editorDirector == nil &&
                    !vm.filmAgent.isRunning && !vm.isPlaying && !vm.isRecording {
                    vm.play()
                }
                DiagLog.note("提交", "\(ticket) 结束 · \(Int((ProcessInfo.processInfo.systemUptime - started) * 1000))ms")
            }
            // Give the progress/cancel controls a chance to appear before
            // starting parsing or any network/attachment preparation.
            await Task.yield()
            guard !Task.isCancelled else { return }
            guard vm.documentEpoch == epoch, vm.activeChatSessionID == session,
                  !showTasks, vm.chatDraft == draft, canSubmit,
                  attachments.items.map(\.id) == media else {
                DiagLog.error("提交", "\(ticket) 提交前状态已变化")
                vm.showToast("输入或工程状态已变化，指令未发送，请重试。", error: true)
                return
            }
            if let styleConfiguration {
                guard scenePhase == .active,media.isEmpty,vm.effectivePlannerKind == .cloud,
                      vm.filmConfigurationID==styleConfiguration else {
                    vm.showToast("模型或窗口状态已变化，画风直出未发送。",error:true)
                    return
                }
            }
            if let reviewConfiguration=inkPreviewConfiguration ?? reviewConfiguration {
                guard scenePhase == .active,media.isEmpty,vm.effectivePlannerKind == .cloud,
                      inkPreviewConfiguration==nil || hasInkPreview,
                      vm.filmConfigurationID==reviewConfiguration else {
                    vm.showToast("模型设置已变化，未发送审片请求。",error:true)
                    return
                }
            }
            if let id = resumingDubbing {
                guard scenePhase == .active, text == draft, media.isEmpty,
                      vm.filmDubbingOffer(basketID:attachments.filmBasketID)?.id == id else { return }
                await vm.continueFilmDubbing(id)
                return
            }
            if let id = continuing {
                guard scenePhase == .active, text == draft,
                      vm.filmDrawingOffer(basketID:attachments.filmBasketID)?.id == id else { return }
                if media.isEmpty { await vm.continueConversationFilm(id) }
                else { _ = await attachments.submit(text,to:vm,continuing:id) }
                return
            }
            // Text-only turns do not enter the attachment importer at all.
            if media.isEmpty {
                DiagLog.note("提交", "\(ticket) 进入文字指令路由")
                await vm.sendChat(text,standaloneReviewConfiguration:reviewConfiguration,inkPreviewConfiguration:inkPreviewConfiguration,studyStyle:studyStyle,autoPortrait:autoPortrait,pairedPortrait:pairedPortrait,wardrobePortrait:wardrobePortrait)
                return
            }
            DiagLog.note("提交", "\(ticket) 进入附件处理")
            _ = await attachments.submit(text, to: vm)
        }
    }

    private func cancelSubmission() {
        guard let submission, !submission.isCancelled else { return }
        submissionCancelling = true
        DiagLog.note("提交", "用户取消当前请求")
        submission.cancel()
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

private struct TurnaroundSVG: Transferable {
    let bytes: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .svg) { item in item.bytes }
    }
}

private struct FilmTurnaroundGallery: View {
    let art: [FilmTurnaround]
    var body: some View {
        ForEach(art.indices,id:\.self) { i in
            let sheet = art[i]
            VStack(alignment:.leading,spacing:8) {
                Text(sheet.name).font(.headline)
                if let image = UIImage(data:sheet.preview) {
                    Image(uiImage:image).resizable().scaledToFit()
                        .accessibilityLabel(sheet.name+" 的主视角、正面和背面")
                }
                ShareLink(item:TurnaroundSVG(bytes:sheet.svg),preview:SharePreview(sheet.name+" · 三视图")) {
                    Label("分享矢量设定图 · SVG",systemImage:"square.and.arrow.up")
                }
            }
        }
        Text("设定图仅保留在本次制作结果中，请在下一次制作前分享保存。")
            .font(.footnote).foregroundStyle(.secondary)
    }
}


/// Separate renderer and asset window from both production and the
/// editable canvas. Only the frame currently on screen leaves the actor.
private actor FilmPreviewReader {
    private var engine:Renderer?

    func picture(_ timeline:FilmPreviewTimeline,frame:Int,moving:Bool) throws -> CGImage {
        try Task.checkCancellation()
        guard let renderer=engine ?? Renderer.make(),renderer.setupError==nil else {
            throw DirectionFailure("无法启动逐帧预演。")
        }
        let project=timeline.project
        if engine==nil {
            renderer.prepare(project:project,streamingShotAssets:true)
            engine=renderer
        }
        try Task.checkCancellation()
        let width=moving ? 640 : 1280
        let height=moving ? 360 : 720
        let time=project.frameClock.seconds(frame)
        return try autoreleasepool {
            // Playback follows the centre exposure. On pause show the
            // actual shutter integration at double the display resolution.
            let bytes=renderer.reviewFrame(project:project,time:time,width:width,height:height,moving:moving)
            try Task.checkCancellation()
            let info:CGBitmapInfo=[.byteOrder32Little,CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue)]
            guard let bytes,bytes.count==width*height*4,
                  let provider=CGDataProvider(data:Data(bytes) as CFData),
                  let space=CGColorSpace(name:CGColorSpace.sRGB),
                  let image=CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,
                                    bytesPerRow:width*4,space:space,bitmapInfo:info,provider:provider,
                                    decode:nil,shouldInterpolate:true,intent:.defaultIntent) else {
                throw DirectionFailure("无法绘制第 \(frame) 帧。")
            }
            return image
        }
    }

    func release() { engine=nil }
}

private struct FilmMotionPreview:View {
    @Environment(\.scenePhase) private var phase
    let timeline:FilmPreviewTimeline
    let samples:[FilmPreviewReel.Sample]
    @Binding var frame:Int
    let fallback:() -> Void
    @State private var reader=FilmPreviewReader()
    @State private var image:CGImage?
    @State private var presented:Int?
    @State private var playing=false
    @State private var loop=false
    @State private var speed=1.0
    @State private var revision=0

    private var shot:Int { timeline.shot(frame) }
    private var end:Int { timeline.frames-1 }
    private var range:Range<Int> { timeline.cuts[shot] }

    private func seek(_ target:Int,play:Bool=false) {
        playing=play
        frame=timeline.clamp(target)
        revision &+= 1
    }

    @MainActor private func present(_ job:Int) async {
        guard phase == .active,revision==job else { return }
        let animate=playing
        let take=loop ? range : 0..<timeline.frames
        let rate=timeline.rate*speed
        var origin=frame,cursor=frame
        var start:TimeInterval?,deadline:TimeInterval?
        var readback:TimeInterval=0
        do {
            // Coalesce drag events before a full exposure. An obsolete
            // job must never replace a more recent seek.
            if !animate { try await Task.sleep(nanoseconds:32_000_000) }
            while !Task.isCancelled,revision==job,phase == .active {
                // Draw one picture ahead on the reader. Sleep only for
                // the time left after readback. A slow frame can arrive
                // late but a fast one must never replace its predecessor
                // before the scheduled presentation.
                let began=ProcessInfo.processInfo.systemUptime
                let still=try await reader.picture(timeline,frame:cursor,moving:animate)
                try Task.checkCancellation()
                let finished=ProcessInfo.processInfo.systemUptime
                if let deadline,deadline>finished {
                    try await Task.sleep(for:.seconds(deadline-finished))
                }
                try Task.checkCancellation()
                guard revision==job,phase == .active else { return }
                image=still
                presented=cursor
                frame=cursor
                guard animate else { return }
                let now=ProcessInfo.processInfo.systemUptime
                // Exclude pipeline setup and asset preparation at entry.
                if start != nil {
                    let cost=min(2/rate,max(0,finished-began))
                    readback=readback==0 ? cost : readback*0.74+cost*0.26
                }
                let zero=start ?? now
                start=zero
                // A late contact must survive the next refresh even
                // if readback of the following picture is already done.
                let linger=now+min(1.0/60.0,1.0/rate)
                if cursor==take.upperBound-1 {
                    let due=max(linger,zero+Double(cursor-origin+1)/rate)
                    if !loop {
                        if due>now { try await Task.sleep(for:.seconds(due-now)) }
                        try Task.checkCancellation()
                        guard revision==job,phase == .active else { return }
                        seek(cursor)
                        return
                    }
                    cursor=take.lowerBound
                    origin=cursor
                    deadline=due
                    start=nil
                } else {
                    cursor=timeline.queued(after:cursor,origin:origin,elapsed:now-zero,speed:speed,
                                           readback:readback,stop:take.upperBound-1)
                    deadline=max(linger,zero+Double(cursor-origin)/rate)
                }
            }
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled,revision==job,phase == .active else { return }
            playing=false
            fallback()
        }
    }

    var body:some View {
        let job=revision
        VStack(alignment:.leading,spacing:14) {
            Color.black.aspectRatio(16.0/9,contentMode:.fit)
                .overlay {
                    if let image {
                        Image(decorative:image,scale:1).resizable().scaledToFit()
                    }
                    if presented != frame { ProgressView().tint(.white) }
                }
                .clipShape(RoundedRectangle(cornerRadius:10))
                .accessibilityElement(children:.ignore)
                .accessibilityLabel(presented.map { "第 \(timeline.shot($0)+1) 镜，第 \($0) 帧" } ?? "正在载入画面")
            transport
            HStack {
                Text("镜 \(shot+1) / \(timeline.cuts.count)").font(.headline)
                Spacer()
                Text("F\(frame) · "+String(format:"%.2f 秒",Double(frame)/timeline.rate))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(timeline.beats[shot])
            if !timeline.cuts.isEmpty {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:8) {
                        let marks=timeline.accents[shot]
                        let checks=[range.lowerBound,(range.lowerBound+range.upperBound-1)/2,range.upperBound-1]
                        Text(marks.isEmpty ? "取景帧" : "动作帧").font(.subheadline).foregroundStyle(.secondary)
                        ForEach(marks.isEmpty ? Array(Set(checks)).sorted() : marks,id:\.self) { target in
                            Button { seek(target) } label: {
                                Text("F\(target)").font(.callout.monospacedDigit())
                                    .frame(minWidth:44,minHeight:28)
                            }
                            .buttonStyle(.bordered)
                            .tint(target==frame ? Color.accentColor : Color.secondary)
                            .accessibilityLabel("查看第 \(target) 帧")
                            .accessibilityIdentifier("chat.preview.acting.\(target)")
                        }
                    }
                }
            }
            HStack(spacing:16) {
                Picker("播放速度",selection:$speed) {
                    Text("¼×").tag(0.25)
                    Text("½×").tag(0.5)
                    Text("1×").tag(1.0)
                }.pickerStyle(.segmented).frame(maxWidth:222)
                Button { loop.toggle() } label: {
                    Label("单镜循环",systemImage:"repeat.1").font(.subheadline)
                }.buttonStyle(.bordered).tint(loop ? Color.accentColor : Color.secondary)
                .accessibilityValue(loop ? "开启" : "关闭")
            }
            Divider()
            strip
            Text("拖动查看任意一帧，点镜头可跳到开头。播放时按原片时间定位，设备繁忙时会跳帧。暂停后显示更清晰的画面。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .task(id:job) { await present(job) }
        .onChange(of:speed) { _,_ in if playing { seek(frame,play:true) } }
        .onChange(of:loop) { _,_ in if playing { seek(frame,play:true) } }
        .onChange(of:phase) { _,state in
            seek(frame)
            if state != .active { Task { await reader.release() } }
        }
        .onDisappear { Task { await reader.release() } }
    }

    private var transport:some View {
        HStack(spacing:4) {
            Button { seek(frame-1) } label: {
                Image(systemName:"backward.frame.fill").frame(width:44,height:44)
            }.disabled(frame==0).accessibilityLabel("上一帧")
            Button {
                let restart=loop ? range.upperBound-1 : end
                let first=loop ? range.lowerBound : 0
                seek(!playing && frame==restart ? first : frame,play:!playing)
            } label: {
                Image(systemName:playing ? "pause.fill" : "play.fill").frame(width:44,height:44)
            }.disabled(end==0).accessibilityLabel(playing ? "暂停" : "播放")
            Slider(value:Binding(get:{ Double(frame) },set:{ seek(Int($0.rounded())) }),
                   in:0...Double(max(1,end)),step:1)
                .disabled(end==0).accessibilityLabel("逐帧预演进度")
                .accessibilityValue("第 \(frame) 帧").accessibilityIdentifier("chat.preview.scrubber")
            Button { seek(frame+1) } label: {
                Image(systemName:"forward.frame.fill").frame(width:44,height:44)
            }.disabled(frame==end).accessibilityLabel("下一帧")
        }.buttonStyle(.plain)
    }

    private var strip:some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal,showsIndicators:false) {
                LazyHStack(spacing:8) {
                    ForEach(timeline.cuts.indices,id:\.self) { i in
                        let take=timeline.cuts[i]
                        Button { seek(take.lowerBound) } label: {
                            VStack(alignment:.leading,spacing:4) {
                                FilmShotPoster(sample:samples.first(where:{ $0.shot==i+1 && $0.midpoint }))
                                Text("镜 \(i+1) · F\(take.lowerBound)").font(.caption.monospacedDigit())
                            }.padding(5).background(i==shot ? Theme.cardHighlight : Theme.card,
                                                      in:RoundedRectangle(cornerRadius:9))
                        }.buttonStyle(.plain).id(i).accessibilityLabel("跳到第 \(i+1) 镜")
                    }
                }
            }.frame(minHeight:92)
            .onChange(of:shot) { _,next in proxy.scrollTo(next,anchor:.center) }
        }
    }
}

private struct FilmShotPoster:View {
    let sample:FilmPreviewReel.Sample?
    @State private var poster:UIImage?

    var body:some View {
        Group {
            if let poster { Image(uiImage:poster).resizable().scaledToFit() }
            else { Image(systemName:"film") }
        }
        .frame(width:100,height:56)
        .clipShape(RoundedRectangle(cornerRadius:5))
        .task(id:sample?.frame) {
            guard let sample,let original=UIImage(data:sample.image) else { poster=nil;return }
            let thumbnail=await original.byPreparingThumbnail(ofSize:CGSize(width:220,height:124))
            if !Task.isCancelled { poster=thumbnail ?? original }
        }
    }
}

/// The completed preview remains independent of canvas playback.
private struct FilmPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let reel:FilmPreviewReel
    @State private var position=0
    @State private var useSamples=false
    @State private var unavailable=false
    @State private var cursor=0
    @State private var playing=false

    private var sample:FilmPreviewReel.Sample { reel.samples[cursor] }
    private var last:Int { reel.samples.count-1 }

    private func selectSample() {
        let shot=reel.timeline.map { $0.shot(position)+1 }
        let indices=reel.samples.indices.filter { reel.samples[$0].shot==shot }
        // Prefer a picture in the same shot, even for a cut where the
        // nearest frame in the other shot is only a single tick away.
        let pool=indices.isEmpty ? Array(reel.samples.indices) : indices
        cursor=pool.min { abs(reel.samples[$0].frame-position)<abs(reel.samples[$1].frame-position) } ?? 0
        useSamples=true
    }

    private func seek(_ index:Int) {
        playing=false
        cursor=min(last,max(0,index))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let timeline=reel.timeline,!useSamples {
                    FilmMotionPreview(timeline:timeline,samples:reel.samples,frame:$position) {
                        unavailable=true
                        selectSample()
                    }.id(timeline.id).padding()
                } else {
                    if unavailable {
                        Text("逐帧渲染暂时不可用，已切到抽样预演。").font(.footnote)
                            .foregroundStyle(.secondary).padding(.horizontal)
                    }
                    sampleView
                }
            }
            .navigationTitle("回看预演").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if reel.timeline != nil {
                    ToolbarItem(placement:.topBarLeading) {
                        Button(useSamples ? "逐帧回看" : "看抽样图") {
                            playing=false
                            unavailable=false
                            if useSamples {
                                position=sample.frame
                                useSamples=false
                            } else { selectSample() }
                        }
                    }
                }
                ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .onChange(of:phase) { _,p in if p != .active { playing=false } }
        .onChange(of:reel.timeline?.id) { _,next in
            if next==nil && !useSamples { selectSample() }
        }
        .task(id:playing) {
            guard playing else { return }
            while cursor<last {
                let gap=reel.samples[cursor+1].frame-sample.frame
                do { try await Task.sleep(for:.seconds(Double(gap)/reel.rate)) }
                catch { return }
                guard !Task.isCancelled,playing,cursor<last else { return }
                cursor+=1
            }
            playing=false
        }
    }

    private var sampleView:some View {
        VStack(alignment:.leading,spacing:16) {
            if let still=UIImage(data:sample.image) {
                Image(uiImage:still).resizable().scaledToFit()
                    .frame(maxWidth:.infinity)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius:10))
                    .accessibilityLabel("第 \(sample.shot) 镜，第 \(sample.frame) 帧")
            }
            controls
            HStack {
                Text("第 \(sample.shot) / \(reel.shots) 镜").font(.headline)
                Spacer()
                Text("F\(sample.frame) · "+String(format:"%.2f 秒",Double(sample.frame)/reel.rate))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(sample.beat).font(.body)
            Divider()
            Text("抽样预演 · \(reel.samples.count) 帧").font(.subheadline.weight(.semibold))
            shotStrip
            Text(reel.omitted==0 ? "按原片节奏切换抽样帧。下一次制作或切换任务后清除。" :
                 "受内存限制，省略了 \(reel.omitted) 个样本。下一次制作或切换任务后清除。")
                .font(.footnote).foregroundStyle(.secondary)
        }.padding()
    }

    private var controls:some View {
        HStack(spacing:4) {
            Button { seek(cursor-1) } label: {
                Image(systemName:"backward.frame.fill").frame(width:44,height:44)
            }.disabled(cursor==0).accessibilityLabel("上一张")
            Button {
                if cursor==last { cursor=0 }
                playing.toggle()
            } label: {
                Image(systemName:playing ? "pause.fill" : "play.fill").frame(width:44,height:44)
            }.disabled(last==0).accessibilityLabel(playing ? "暂停" : "播放抽样帧")
            Slider(value:Binding(get:{ Double(cursor) },set:{ seek(Int($0.rounded())) }),
                   in:0...Double(max(1,last)),step:1)
                .disabled(last==0)
                .accessibilityLabel("预演进度").accessibilityValue("第 \(cursor+1) 张")
                .accessibilityIdentifier("chat.preview.scrubber")
            Button { seek(cursor+1) } label: {
                Image(systemName:"forward.frame.fill").frame(width:44,height:44)
            }.disabled(cursor==last).accessibilityLabel("下一张")
        }.buttonStyle(.plain)
    }

    private var shotStrip:some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal,showsIndicators:false) {
                LazyHStack(spacing:8) {
                    ForEach(reel.samples.indices.filter { reel.samples[$0].midpoint },id:\.self) { i in
                        let entry=reel.samples[i]
                        Button { seek(i) } label: {
                            VStack(alignment:.leading,spacing:5) {
                                if let image=UIImage(data:entry.image) {
                                    Image(uiImage:image).resizable().scaledToFit()
                                        .frame(width:100,height:56)
                                        .clipShape(RoundedRectangle(cornerRadius:6))
                                }
                                Text("镜 \(entry.shot)").font(.caption.weight(.medium))
                            }.padding(5).background(sample.shot==entry.shot ? Theme.cardHighlight : Theme.card,
                                                     in:RoundedRectangle(cornerRadius:9))
                        }.buttonStyle(.plain).id("shot-\(entry.shot)").accessibilityLabel("跳到第 \(entry.shot) 镜")
                    }
                }
            }
            .frame(minHeight:92)
            .onChange(of:sample.shot) { _,n in reader.scrollTo("shot-\(n)",anchor:.center) }
        }
    }
}

/// Only completed steps are displayed as complete. The current operation and
/// its progress always come from the running job, never a decorative timer.
private struct AgentFilmCard: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.scenePhase) private var phase
    @State private var expanded = false
    @State private var showTurnarounds = false
    @State private var voicePrompt: FilmVoiceReview?
    let compact: Bool
    let playMovie: (URL) -> Void
    let dismiss: () -> Void
    let review: () -> Void
    let openReel: () -> Void
    let emptyBasket:Bool
    let offer: FilmDrawingOffer?
    let dubbing: FilmDubbingOffer?
    let canResume: Bool
    let resume: (UUID) -> Void
    let resumeDubbing: (UUID) -> Void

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
            if !film.isRunning, !film.turnarounds.isEmpty {
                Button { showTurnarounds = true } label: {
                    Label("角色三视图 · \(film.turnarounds.count) 张",systemImage:"rectangle.split.3x1")
                        .frame(minHeight:44)
                }
                .accessibilityIdentifier("chat.agent.turnarounds")
                .sheet(isPresented:$showTurnarounds) {
                    NavigationStack {
                        ScrollView {
                            LazyVStack(alignment:.leading,spacing:20) {
                                FilmTurnaroundGallery(art:film.turnarounds)
                            }.padding()
                        }
                        .navigationTitle("角色三视图")
                        .toolbar { Button("完成") { showTurnarounds = false } }
                    }
                }
            }
            if film.isRunning, let started = film.startedAt {
                TimelineView(.periodic(from: started, by: 1)) { tick in
                    let total = max(0, Int(tick.date.timeIntervalSince(started)))
                    let stage = max(0, Int(tick.date.timeIntervalSince(film.stageStartedAt ?? started)))
                    Text("总耗时 \(total / 60):\(String(format: "%02d", total % 60)) · 当前阶段 \(stage) 秒 · \(Int((film.progress ?? 0) * 100))%")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                        .accessibilityIdentifier("chat.agent.elapsed")
                }
                if let label=film.cloudRequest {
                    let reviewCount=film.inkRequestCount>0 ? " · 其中原画回看 \(film.inkRequestCount) 次" : ""
                    Text("等待模型 · \(label) · 累计 \(film.requestCount) 次请求\(reviewCount)")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                        .accessibilityIdentifier("chat.agent.modelWait")
                } else if !compact {
                    Text("切换 App 后，系统可能暂停制作。")
                        .font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
            if film.saveWarning {
                Label(film.savedDraftID == nil ? "本次进度未写入，请检查可用空间。" : "最新进度未写入，可从上一个存档继续。",
                      systemImage:"exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.orange)
                    .accessibilityIdentifier("chat.agent.storageWarning")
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
                if let dubbing {
                    HStack(spacing:10) {
                        Button {
                            guard phase == .active else { return }
                            resumeDubbing(dubbing.id)
                        } label: {
                            Label("继续配音",systemImage:"arrow.clockwise")
                                .font(.subheadline.weight(.semibold)).frame(minHeight:44)
                        }
                        .accessibilityIdentifier("chat.agent.retryDubbing")
                        .disabled(!canResume || phase != .active)
                        Text("复用 \(dubbing.reused) 段本机音频\n另确认最多 \(dubbing.pending) 次请求")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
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
            }
            if !film.isRunning,film.outputURL==nil {
                HStack(spacing:12) {
                    if let reel=film.reel {
                        Button(action:openReel) {
                            Label("回看 \(reel.shots) 镜",systemImage:"film.stack").frame(minHeight:44)
                        }
                        .accessibilityIdentifier("chat.agent.replay")
                    }
                    if let id=film.savedDraftID,offer==nil,dubbing==nil,vm.hasSavedFilmProgress {
                        Button {
                            Task { await vm.continueSavedFilm(expected:id) }
                        } label: {
                            Label("继续成片",systemImage:"arrow.clockwise").frame(minHeight:44)
                        }
                        .disabled(!emptyBasket || !canResume || phase != .active)
                        .accessibilityIdentifier("chat.agent.continueSaved")
                        .accessibilityHint("复用本机存档，未完成的模型请求可能计费")
                    }
                }
                .buttonStyle(.bordered)
                .font(.subheadline.weight(.medium))
            } else if !film.isRunning, let url = film.outputURL {
                HStack(spacing: 12) {
                    Button { playMovie(url) } label: {
                        Label("播放成片", systemImage: "play.fill").frame(minHeight:44)
                    }
                    .accessibilityIdentifier("chat.agent.play")
                    if vm.project.productionSource != nil {
                        let flagged = film.deliveryReport?.needsReview == true
                        Button(action:review) {
                            Label(flagged ? "待复核" : "修镜",systemImage:flagged ? "exclamationmark.circle" : "film")
                                .frame(minHeight:44)
                        }
                        .accessibilityIdentifier("chat.agent.review")
                    }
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
        .sheet(item:$voicePrompt) { review in
            FilmVoiceReviewSheet(review:review) { approved,choices in
                vm.answerFilmVoice(review.id,approved:approved && phase == .active,choices:choices)
            }
        }
    }
}

/// The menu supplies a header only to unmarked prose. Explicit requests keep
/// their clocks, routing prefixes and offline restrictions.
enum ChatStoryAction {
    /// Only the explicit style action grants delivery intent. Preserve locked
    /// beats. Never promote a preview or inherit a frame upload permission.
    static func styledMovie(_ draft:String,style:FilmAgentStory.FilmStyle) -> String? {
        let raw=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty,raw.utf8.count<=FilmAgentStory.NovelEditPlan.byteLimit,
              !DirectorRequest.requestsLocalOnly(raw),!DirectorRequest.requestsPreviewOnly(raw),
              !StudioReview.request(raw).preview,!DirectorVisualConsent.split(raw).enabled else { return nil }
        let controls=FilmAgentStory.productionControls(raw)
        guard !controls.reuseCast,!controls.turnaround,!controls.story.isEmpty else { return nil }
        let request=movie(raw)
        let goal=DirectorRequest.explicitAgentGoal(request) ?? request
        guard !DirectorRequest.requestsLocalOnly(goal),!DirectorRequest.requestsPreviewOnly(goal),
              !offerSeries(controls.story,request:request) else { return nil }
        let result=FilmAgentStory.addingProductionControl(style.marker,to:request)
        return result.utf8.count<=FilmAgentStory.NovelEditPlan.byteLimit ? result : nil
    }

    static func isProse(_ raw:String) -> Bool {
        // A cheap visual hint only. Never parse the full novel per keystroke.
        let lead = raw.prefix(256)
        return lead.hasPrefix("小说成片") || lead.hasPrefix("剧情成片") ||
            lead.contains("。") || lead.contains("”") || lead.contains("\n") || lead.count >= 100
    }

    static func offerSeries(_ raw:String,request:String) -> Bool {
        // Only plain prose can be split without discarding user-owned
        // clocks, preview/Agent scopes, explicit delivery or local controls.
        guard raw.utf8.count <= FilmEpisodePlan.inputLimit,
              !StudioReview.request(raw).preview, !DirectorRequest.requestsLocalOnly(raw),
              DirectorRequest.explicitAgentGoal(raw) == nil, FilmAgentStory.storyBody(raw) == nil,
              !FilmAgentStory.ShotTiming.claims(raw), !DirectorVisualConsent.split(raw).enabled else { return false }
        if request.utf8.count > FilmAgentStory.NovelEditPlan.byteLimit { return true }
        // Respect quoted punctuation when the single-film parser accepts it.
        if (try? FilmAgentStory.VoicePlan.parse(StudioReview.request(request).prompt)) != nil { return false }
        return FilmAgentStory.storyBeats(raw).count > FilmAgentStory.storyShots.upperBound
    }

    /// One-use permission travels in a separate ticket. The story text
    /// alone is never permission to send even one image.
    static func inkPreview(_ draft:String) -> String? {
        let raw=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty,raw.utf8.count<=FilmAgentStory.NovelEditPlan.byteLimit,
              !DirectorRequest.requestsLocalOnly(raw),DirectorRequest.explicitAgentGoal(raw)==nil,
              !DirectorVisualConsent.split(raw).enabled else { return nil }
        let request=novelPreview(raw)
        let input=StudioReview.request(request)
        let body=input.prompt
        let controls=FilmAgentStory.productionControls(body)
        guard input.preview,request.utf8.count<=FilmAgentStory.NovelEditPlan.byteLimit,
              !DirectorRequest.requestsLocalOnly(body),!DirectorVisualConsent.split(body).enabled,
              !controls.originalArt,!controls.reuseCast,!controls.turnaround,
              FilmAgentStory.isNovelEntry(body),!(FilmAgentStory.storyBody(body) ?? "").isEmpty,
              !offerSeries(raw,request:request) else { return nil }
        return request
    }

    static func reviewedMovie(_ draft:String) -> String? {
        let raw=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty,raw.utf8.count<=FilmAgentStory.NovelEditPlan.byteLimit,
              !DirectorRequest.requestsPreviewOnly(raw),!DirectorRequest.requestsLocalOnly(raw) else { return nil }
        let request=movie(raw)
        let input=StudioReview.request(request)
        let goal=DirectorRequest.explicitAgentGoal(input.prompt) ?? input.prompt
        guard !input.preview,!DirectorRequest.requestsLocalOnly(input.prompt),
              !DirectorRequest.requestsLocalOnly(goal),!DirectorRequest.requestsPreviewOnly(goal),
              !offerSeries(raw,request:request) else { return nil }
        let consent=DirectorVisualConsent.split(request)
        guard !FilmAgentStory.productionControls(consent.story).reuseCast else { return nil }
        return consent.story+"\n"+DirectorVisualConsent.marker
    }

    static func movie(_ raw:String) -> String { compose(raw, preview:false) }
    static func novelPreview(_ raw:String) -> String { compose(raw, preview:true) }
    /// The workbench opens on this text. Prose without a shot list gets the
    /// preview novel header; a story that already carries a body or per-shot
    /// clocks keeps its exact input, prefixes included, so every change
    /// there is the user's and never the menu's.
    static func novelWorkbench(_ raw:String) -> String {
        let trimmed = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let input = StudioReview.request(trimmed)
        let goal = DirectorRequest.explicitAgentGoal(input.prompt) ?? input.prompt
        let explicit = FilmAgentStory.storyBody(goal) != nil || FilmAgentStory.ShotTiming.claims(goal)
        return explicit ? trimmed : novelPreview(trimmed)
    }

    private static func compose(_ raw:String, preview:Bool) -> String {
        let input = StudioReview.request(raw)
        let prefix = preview || input.preview ? "预演：" : ""
        let agent = DirectorRequest.explicitAgentGoal(input.prompt)
        let goal = agent ?? input.prompt
        if FilmAgentStory.storyBody(goal) != nil || FilmAgentStory.ShotTiming.claims(goal) {
            return prefix + input.prompt
        }
        let local = DirectorRequest.requestsLocalOnly(input.prompt) ? "仅本机，" : ""
        // The delivery button must not change attribution of a post-quoted
        // speaker or skip source-span adaptation for the same bare prose.
        let header = "小说成片："
        let lead = agent == nil ? "" : "Agent："
        return prefix + local + lead + header + DirectorRequest.withoutLocalPrefix(goal)
    }
}

private struct NovelWorkbenchDraft: Identifiable {
    let id = UUID()
    let draft: String
    let session: UUID
    let document: UUID
    let baseline: String
    init(draft:String, session:UUID, document:UUID) {
        self.draft = draft
        self.session = session
        self.document = document
        baseline = ChatStoryAction.novelWorkbench(draft)
    }
}

/// A local shot list for the composer draft. Parsing, merging and splitting
/// stay on the device inside this sheet; the draft changes only when the user
/// says 写回草稿, and never over a draft, chat or document that moved on.
private struct NovelWorkbenchSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    let snapshot: NovelWorkbenchDraft
    @State private var parsedText: String?
    @State private var suggestionError: String?
    @State private var beforeCuts: String?
    @State private var text: String
    @State private var tab = 1
    @State private var plan: NovelEditPlan?
    @State private var failure: String?
    @State private var tooLong = false
    private static let fps = Double(FilmAgentStory.frameRate)
    private static let parseLimit = 20_000

    init(snapshot:NovelWorkbenchDraft) {
        self.snapshot = snapshot
        _text = State(initialValue:snapshot.baseline)
    }

    /// The composer, the chat or the document moved on while this was open.
    private var stale: Bool {
        vm.activeChatSessionID != snapshot.session || vm.documentEpoch != snapshot.document || vm.chatDraft != snapshot.draft
    }

    private var blocked: String? {
        if stale { return "草稿、会话或工程已变化，本次不能写回。请取消后重新打开。" }
        if vm.chatBusy || vm.isPlanning || vm.filmAgent.isRunning || vm.filmAgent.hasDrawingHold { return "请先完成当前操作，再写回草稿。" }
        return nil
    }

    private var canWrite: Bool {
        scenePhase == .active && blocked == nil && !tooLong && failure == nil &&
            plan != nil && text == parsedText && text != snapshot.draft
    }

    private func restore() {
        beforeCuts = nil
        text = snapshot.baseline
    }

    private func suggestCuts() {
        do {
            let updated = try NovelEditPlan.suggestingCuts(in:text)
            beforeCuts = text
            text = updated
        } catch {
            suggestionError = error.localizedDescription
        }
    }

    private func editShot(_ event:Int, _ operation:DirectorNovelAdaptation.Operation) {
        do {
            let source = try DirectorNovelAdaptation.Source(text)
            let edit = DirectorNovelAdaptation.Edit(event:event,operation:operation,clause:operation == .split ? 1 : nil)
            let changed = try source.apply(.init(edits:[edit]))
            beforeCuts = text
            text = changed.text
            suggestionError = nil
        } catch {
            suggestionError = error.localizedDescription
        }
    }

    private func writeBack() {
        guard canWrite else { return }
        vm.chatDraft = FilmAgentStory.addingProductionControl(FilmAgentStory.lockedAdaptationMarker,to:text)
        dismiss()
    }

    private static func seconds(_ frames:Int) -> String {
        var value = String(format:"%.3f", Double(frames) / fps)
        while value.hasSuffix("0") { value.removeLast() }
        if value.hasSuffix(".") { value.removeLast() }
        return value
    }

    private static func duration(_ frames:Int?, locked:Bool) -> String {
        guard locked, let frames else { return "未锁定" }
        return "\(frames) 帧 · \(seconds(frames)) 秒"
    }

    private static func speech(_ speaker:String?, _ dialogue:String?) -> String? {
        switch (speaker, dialogue) {
        case let (name?, line?): return name + "：“" + line + "”"
        case let (name?, nil): return name + "：（无台词）"
        case let (nil, line?): return "“" + line + "”"
        default: return nil
        }
    }

    private static func facts(_ plan: NovelEditPlan) -> String {
        if plan.localOnly { return "仅本机 · 可编辑，发送后不会请求云端制作" }
        var items = [plan.preview ? "发送后云端预演" : "发送后云端制作", "可能计费"]
        if plan.visualReview { items.append("含云端视觉审片") }
        if plan.cloudVoice { items.append(plan.preview ? "预演不配音" : "云端配音待确认") }
        return items.joined(separator:" · ")
    }

    @ViewBuilder private var status: some View {
        VStack(alignment:.leading, spacing:4) {
            if let failure {
                Label(failure, systemImage:"exclamationmark.triangle.fill")
                    .font(.subheadline).foregroundStyle(.red)
                    .fixedSize(horizontal:false,vertical:true)
                Text(verbatim:"到「原文」修改标点或时长后会自动重新解析。")
                    .font(.caption).foregroundStyle(Theme.secondary)
            } else if tooLong {
                Text(verbatim:"原文超过 \(Self.parseLimit) 字，未解析。请删减后再写回。")
                    .font(.subheadline).foregroundStyle(.red)
            } else if let plan {
                HStack(alignment:.firstTextBaseline) {
                    Text(verbatim:plan.locked ? "总时长 \(plan.seconds) 秒 · 已锁定" : "总时长约 \(plan.seconds) 秒 · 未锁定")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    Spacer()
                    Text(verbatim:"\(plan.rows.count) 镜").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                Text(verbatim:Self.facts(plan))
                    .font(.caption).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            } else {
                Text(verbatim:"正在本机解析…").font(.caption).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth:.infinity, alignment:.leading)
        .padding(.horizontal,16).padding(.bottom,8)
    }

    @ViewBuilder private var actions: some View {
        Button("恢复打开时文字") { restore() }
            .buttonStyle(.bordered)
            .disabled(text == snapshot.baseline)
            .accessibilityIdentifier("chat.novelWorkbench.restore")
        Button("写回草稿") { writeBack() }
            .buttonStyle(.borderedProminent)
            .disabled(!canWrite)
            .accessibilityIdentifier("chat.novelWorkbench.write")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing:0) {
                Picker("视图", selection:$tab) {
                    Text("原文").tag(1)
                    Text("分镜").tag(0)
                }
                .pickerStyle(.segmented).padding(.horizontal,16).padding(.vertical,8)
                status
                if tab == 0 {
                    ScrollView {
                        if let suggestionError {
                            Text(suggestionError).font(.caption).foregroundStyle(Theme.secondary).padding(.horizontal,16)
                        }
                        LazyVStack(alignment:.leading, spacing:10) {
                            if let plan {
                                ForEach(plan.rows.indices, id:\.self) { index in
                                    let row = plan.rows[index]
                                    VStack(alignment:.leading, spacing:6) {
                                        Text(verbatim:"镜 \(row.number)" + (row.beat.map { " · 原句 \($0)" } ?? " · 补镜"))
                                            .font(.subheadline.weight(.semibold))
                                        Text(verbatim:Self.duration(row.frames, locked:plan.locked))
                                            .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                                        Text(verbatim:row.text)
                                            .font(.body).textSelection(.enabled)
                                            .fixedSize(horizontal:false,vertical:true)
                                        if let speech = Self.speech(row.speaker, row.dialogue) {
                                            Text(verbatim:speech).font(.body)
                                        }
                                        if let event = row.beat, !plan.locked {
                                            HStack {
                                                Button("在首个逗号拆镜") { editShot(event,.split) }
                                                if plan.rows.contains(where:{ $0.beat == event+1 }) {
                                                    Button("合并下一镜") { editShot(event,.mergeNext) }
                                                }
                                            }.font(.caption).buttonStyle(.bordered)
                                        }
                                    }
                                    .frame(maxWidth:.infinity, alignment:.leading)
                                    .padding(12)
                                    .background(Theme.card,in:RoundedRectangle(cornerRadius:12))
                                    .accessibilityIdentifier("chat.novelWorkbench.row.\(index)")
                                }
                            }
                        }
                        .padding(16)
                    }
                } else {
                    VStack(alignment:.leading, spacing:6) {
                        TextEditor(text:Binding(get:{text},set:{ value in
                            if value != text { beforeCuts = nil }
                            text = value
                        }))
                            .frame(maxWidth:.infinity, minHeight:60, maxHeight:.infinity)
                            .accessibilityIdentifier("chat.novelWorkbench.editor")
                        HStack {
                            Button("按转折拆镜") { suggestCuts() }
                                .disabled(parsedText != text || plan?.locked != false)
                                .accessibilityIdentifier("chat.novelWorkbench.split")
                            if let previous = beforeCuts {
                                Button("撤销拆镜") { text = previous; beforeCuts = nil }
                            }
                        }.font(.subheadline)
                        if let suggestionError {
                            Text(verbatim:suggestionError).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(verbatim:"句号分镜，逗号合镜。可按“忽然”“与此同时”等转折拆镜。在本机编辑，写回后仍需手动发送。")
                            .font(.caption).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("小说分镜工作台").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消", role:.cancel) { dismiss() } }
            }
            .safeAreaInset(edge:.bottom) {
                VStack(spacing:8) {
                    if let blocked {
                        Text(verbatim:blocked)
                            .font(.caption).foregroundStyle(.red)
                            .frame(maxWidth:.infinity, alignment:.leading)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    if typeSize.isAccessibilitySize {
                        VStack(spacing:8) { actions }
                    } else {
                        HStack(spacing:12) { actions }
                    }
                }
                .padding(.horizontal,16).padding(.vertical,10).background(.bar)
            }
            .task(id:text) {
                // Parsed once the typing pauses, never per keystroke.
                plan = nil; parsedText = nil; failure = nil; tooLong = false; suggestionError = nil
                guard text.utf16.count <= Self.parseLimit else { tooLong = true; return }
                guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
                    failure = "没有可分镜的正文。"; return
                }
                do { try await Task.sleep(for:.milliseconds(260)) } catch { return }
                guard !Task.isCancelled else { return }
                do {
                    let parsed = try NovelEditPlan(text)
                    guard !Task.isCancelled else { return }
                    parsedText = text
                    plan = parsed
                } catch {
                    guard !Task.isCancelled else { return }
                    failure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    if tab == 0 { tab = 1 }
                }
            }
        }
    }
}

/// Show the complete, exact outbound payload in a scrollable sheet. An
/// iPhone alert can truncate long dialogue or hide later rows.
private struct FilmVoiceReviewSheet: View {
    let review: FilmVoiceReview
    let answer: (Bool,[FilmVoiceReview.Cast:String]) -> Void
    @State private var chosen: [FilmVoiceReview.Cast:String] = [:]

    var body: some View {
        let rows = review.rows(choices:chosen) ?? review.lines
        let requests = review.requests(for:rows)
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text(verbatim:"小米 MiMo · \(MiMoTTS.model)")
                        .font(.headline)
                    Text(verbatim:MiMoTTS.endpoint)
                        .font(.caption.monospaced()).foregroundStyle(Theme.secondary)
                    Text("只向小米发送标明待请求的台词和音色，不发送分镜、角色名、工程或附件。共 \(rows.count) 句，最多 \(requests) 次请求；发送后取消或失败仍可能计费。")
                        .font(.subheadline)
                    if review.canChooseRoles {
                        ForEach(review.casts.indices,id:\.self) { index in
                            let actor = review.casts[index]
                            let initial = review.lines.first { $0.actor == actor }?.voice ?? ""
                            Picker(selection:Binding(get:{ chosen[actor] ?? initial },set:{ chosen[actor] = $0 })) {
                                ForEach(actor.presets,id:\.self) { voice in Text(verbatim:voice).tag(voice) }
                            } label: {
                                Text(verbatim:actor.role + " · " + actor.language.rawValue)
                            }
                            .pickerStyle(.menu)
                            .accessibilityIdentifier("chat.agent.voice.cast.\(index)")
                        }
                    }
                    if review.isRecovery {
                        Text("已完成的声音只从本机复用，保留上次确认的音色。不发送已完成的台词；失败未返回的请求重发可能再次计费。")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                    ForEach(rows.indices,id:\.self) { i in
                        let take = rows[i]
                        VStack(alignment:.leading,spacing:6) {
                            Text(verbatim:"\(i+1). \(take.role) · \(take.voice)")
                                .font(.subheadline.weight(.semibold))
                            Text(verbatim:"F\(take.frames.lowerBound)–\(take.frames.upperBound-1) · " +
                                 (review.reuses(take) ? "本机复用，不发送" : "待请求"))
                                .font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                            Text(verbatim:take.text)
                                .font(.body).textSelection(.enabled)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(12)
                        .background(Theme.card,in:RoundedRectangle(cornerRadius:12))
                        .accessibilityIdentifier("chat.agent.voice.line.\(i)")
                    }
                }.padding(16)
            }
            .navigationTitle("确认小米配音")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge:.bottom) {
                VStack(spacing:8) {
                    Button("确认发送 · 最多 \(requests) 次") { answer(true,chosen) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("chat.agent.voice.confirm")
                    Button("取消制作",role:.cancel) { answer(false,[:]) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("chat.agent.voice.cancel")
                }
                .frame(maxWidth:.infinity)
                .padding(12)
                .background(.regularMaterial)
            }
        }
        // Swipe dismissal or leaving this window denies the *same* review.
        // The approval button already consumed its token if it was tapped.
        .onDisappear { answer(false,[:]) }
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
        .animuseAppearance()
    }
}

/// Settings and project history are secondary to the shared conversation.
struct ChatSettingsSheet: View {
    @State private var miMoSettings = false
    @AppStorage(AnimuseAppearance.storageKey) private var appearance = AnimuseAppearance.system
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("主题", selection: $appearance) {
                        ForEach(AnimuseAppearance.allCases) { choice in
                            Label(choice.title, systemImage: choice.symbol).tag(choice)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("settings.appearance")
                } header: {
                    Text("外观")
                } footer: {
                    Text("跟随系统时，自动使用 iPhone 或 iPad 的当前外观。主题不会改变动画作品的颜色。")
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("大脑", selection: $vm.plannerKind) {
                        if OnDevicePlannerSupport.available { Text("端侧模型（离线、免费）").tag(PlannerKind.onDevice) }
                        Text("云端模型").tag(PlannerKind.cloud)
                        Text("内置指令（离线）").tag(PlannerKind.builtin)
                    }
                    .onChange(of: vm.plannerKind) { _, _ in vm.savePlannerSettings() }
                    Label2(text: "Agent 使用你配置的 API 模型理解要求、规划和选择工具；Animuse 在本机执行工具、更新画布并保存。离线快捷指令不经过模型。")
                    if vm.plannerKind == .onDevice && !OnDevicePlannerSupport.available {
                        Label2(text: "这台设备的系统里没有端侧模型（需要 iOS 26 以上）。")
                    }
                    if vm.plannerKind == .cloud {
                        CloudServicesRow()
                        CloudProtocolRow()
                        CloudAddressRow()
                        CloudKeyRow()
                        CloudQuickButtonsRow()
                        CloudModelRow()
                        CloudStatusRow()
                        Label2(text: "短片会向你配置的服务发送故事和角色描述。分镜、绘制、返修及审片可能多次调用模型并计费。上传原创画面审片需要另行确认。")
                    }
                } header: { Text("AI") }
                .disabled(!vm.canChangeCloudService)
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
                    #if DEBUG
                    NavigationLink {
                        PhoneDeveloperConsole().environmentObject(vm)
                    } label: {
                        Label("开发调试", systemImage: "hammer")
                    }
                    .accessibilityIdentifier("developer.open")
                    #endif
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
            .tint(Theme.controlTint(appearance.colorScheme ?? colorScheme))
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("设置")
            .sheet(isPresented: $miMoSettings) { MiMoVoiceSettings().environmentObject(vm) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } } }
        }
        .animuseAppearance()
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
        .animuseAppearance()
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
                Text("同一模型服务可参考本任务此前发给它的近期创作请求。不会把完整对话、草稿、附件或台词作为历史发送。")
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

/// Always-visible lower conversation pane, sharing the workspace composer.
private struct SplitChatTranscript<Controls: View>: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let block: () -> String?
    let controls: Controls
    @State private var clearing: UUID?
    @State private var clearFailure: String?
    @State private var followsLatest = true
    @State private var atBottom = true

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.stroke).frame(height: 1)
            transcript
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("chat.split.transcript")
        .background(Theme.panelBackdrop)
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
            controls
            Menu {
                Button("清空", role: .destructive) { clearing = vm.activeChatSessionID }
                    .disabled(block() != nil || (vm.chatMessages.isEmpty && vm.chatDraft.isEmpty))
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("对话管理")
            .accessibilityIdentifier("chat.expanded.menu")
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12)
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
                    bottomAnchor
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("chat.transcript")
            .scrollDismissesKeyboard(.interactively)
            .tracksScrollBottom($atBottom)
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

    /// The target of every "scroll to latest". Whether it is on screen is read from the
    /// scroll geometry; a lazy list re-runs the callbacks of an item near its edge each time
    /// this view re-renders, so writing state from them can loop (it froze the main thread
    /// when the keyboard closed on sending).
    @ViewBuilder private var bottomAnchor: some View {
        let anchor = Color.clear.frame(height: 1).id("chat.transcript.bottom").accessibilityHidden(true)
        if #available(iOS 18.0, *) {
            anchor
        } else {
            anchor.onAppear { settle(true) }.onDisappear { settle(false) }
        }
    }

    /// iOS 17: apply the lazy list's verdict on the next turn of the run loop, once the
    /// layout that produced it has settled.
    private func settle(_ visible: Bool) {
        DispatchQueue.main.async { if atBottom != visible { atBottom = visible } }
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
                    .foregroundStyle(user ? Theme.onAccent : Theme.text)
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

private extension View {
    /// Records whether the content bottom of a scroll view is on screen. The verdict is a
    /// fact of layout, so acting on it cannot feed back into the layout.
    @ViewBuilder func tracksScrollBottom(_ atBottom: Binding<Bool>) -> some View {
        if #available(iOS 18.0, *) {
            onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.visibleRect.maxY >= geometry.contentSize.height - 24
            } action: { _, visible in
                if atBottom.wrappedValue != visible { atBottom.wrappedValue = visible }
            }
        } else {
            self
        }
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
                            if !vm.filmAgent.turnarounds.isEmpty {
                                FilmTurnaroundGallery(art:vm.filmAgent.turnarounds)
                            }
                            if let url = vm.filmAgent.outputURL {
                                ShareLink(item:url) { Label("分享成片",systemImage:"square.and.arrow.up") }
                            }
                        }
                    }
                    ForEach(vm.chatMessages) { message in
                        HStack {
                            if message.role == .user { Spacer(minLength: 40) }
                            Text(message.text).font(.subheadline)
                                .foregroundStyle(message.role == .user ? Theme.onAccent : Theme.text)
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
        .animuseAppearance()
    }
}


/// A project carries its authored shot markers and source excerpts on reopen.
private struct FilmProductionReviewSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var pending: Int?
    @State private var motionShot: Int?
    @State private var motionGoal = ""
    @State private var motion: FilmMotionReview?
    @State private var motionTask: Task<Void,Never>?
    @State private var motionFailure: String?
    @State private var deliveryReport: FilmDeliveryReport?

    var body: some View {
        NavigationStack {
            List {
                if let source = vm.project.productionSource, source.cuts(in:vm.project) != nil {
                    if let report = deliveryReport {
                        Section("最近一次自动交付核验") {
                            if let note = report.reservation {
                                Label("剧情待确认 · "+note,systemImage:"book.closed")
                            }
                            if let numbers = report.reviewShots, !numbers.isEmpty {
                                Text("请复核第 "+numbers.map(String.init).joined(separator:"、")+" 镜")
                                    .foregroundStyle(.orange)
                            }
                            Text("\(report.frames) 帧 · 制作 \(Int(report.elapsed.rounded())) 秒")
                            Text(report.audioCompared ? "已与工程混音对照" : "本次无新混音对照")
                            if let shots = report.visualSamples {
                                Text("云端视觉抽查 \(shots) 镜")
                            } else {
                                Text("未进行云端视觉审片").foregroundStyle(Theme.secondary)
                            }
                            if let shots = report.dialogueSamples {
                                Text("合成口型后复审 \(shots) 镜")
                            }
                            if let frames = report.previewCompared {
                                Text("预览与 MP4 同帧抽查 \(frames) 帧")
                            }
                            if let bytes = report.processPeakBytes {
                                Text("App 进程峰值常驻内存 \(bytes/1_048_576) MiB")
                            }
                            ForEach(report.phases.indices,id:\.self) { i in
                                let phase = report.phases[i]
                                Text("\(phase.name) · \(phase.seconds.formatted(.number.precision(.fractionLength(1)))) 秒")
                                    .font(.caption)
                            }
                        }
                    }
                    ForEach(source.shots.indices,id:\.self) { i in
                        let shot = source.shots[i]
                        let excerpts = source.excerpts(for:shot)
                        Section {
                            Button {
                                vm.scrub(to:vm.project.frameClock.seconds(shot.frames.lowerBound))
                                dismiss()
                            } label: {
                                Label("查看画面",systemImage:"play.rectangle")
                            }
                            ForEach(excerpts.indices,id:\.self) { index in
                                Text(excerpts[index]).textSelection(.enabled)
                            }
                            if let view = shot.actorView { Label(view,systemImage:"person.crop.rectangle") }
                            if !shot.reviewLandmarks.isEmpty {
                                ScrollView(.horizontal,showsIndicators:false) {
                                    HStack {
                                        Text("原始表演抽查帧").font(.caption)
                                        ForEach(shot.reviewLandmarks,id:\.self) { frame in
                                            Button("F\(frame)") {
                                                vm.scrub(to:vm.project.frameClock.seconds(frame))
                                                dismiss()
                                            }
                                            .buttonStyle(.bordered)
                                            .accessibilityLabel("查看第 \(i+1) 镜第 \(frame) 帧")
                                        }
                                    }
                                }
                            }
                            let checks = deliveryReport?.pictureFrames(shot:i+1,cut:shot.frames,
                                total:vm.project.frameClock.count(seconds:vm.project.duration)) ?? []
                            if !checks.isEmpty {
                                ScrollView(.horizontal,showsIndicators:false) {
                                    HStack {
                                        Text("交付异常及邻帧 · 定位当前工程").font(.caption)
                                        ForEach(checks,id:\.self) { frame in
                                            Button("F\(frame)") {
                                                vm.scrub(to:vm.project.frameClock.seconds(frame))
                                                dismiss()
                                            }
                                            .buttonStyle(.bordered)
                                            .accessibilityLabel("在当前工程查看第 \(i+1) 镜的交付核验帧 \(frame)")
                                        }
                                    }
                                }
                            }
                            let findings = shot.findings + (deliveryReport?.perShot[i+1] ?? [])
                            ForEach(Array(findings.enumerated()),id:\.offset) { _,finding in
                                Label(finding,systemImage:"exclamationmark.circle")
                            }
                            ForEach(Array(shot.contacts?.indices ?? (0..<0)),id:\.self) { j in
                                if let contact = shot.contacts?[j] {
                                    Text("已记录手部接触 F\(contact.frames.lowerBound)–F\(contact.frames.upperBound-1)")
                                        .font(.caption)
                                }
                            }
                            Button("按要求返修本镜动作") {
                                motionGoal = ""
                                motionFailure = nil
                                motionShot = i
                            }
                            .disabled(vm.chatBusy || vm.exportTask != nil)
                            if shot.motionVersions?.isEmpty == false {
                                Button("恢复本镜上一版返修") {
                                    do { try vm.restoreInstalledFilmShotVersion(i) }
                                    catch { vm.showToast(error.localizedDescription,error:true) }
                                }
                                .disabled(vm.chatBusy || vm.exportTask != nil)
                            }
                            if shot.undoneMotionVersions?.isEmpty == false {
                                Button("重做本镜返修") {
                                    do { try vm.restoreInstalledFilmShotVersion(i,redo:true) }
                                    catch { vm.showToast(error.localizedDescription,error:true) }
                                }
                                .disabled(vm.chatBusy || vm.exportTask != nil)
                            }
                            if shot.nod?.strength == 1 {
                                Button("减弱这一镜的点头动作") {
                                    Task { await vm.repairInstalledFilmShot(i,softenNod:true) }
                                }
                                .disabled(vm.chatBusy || vm.exportTask != nil)
                            }
                            if shot.canReframe {
                                Button("自动修正这一镜的构图") { pending = i }
                                    .disabled(vm.chatBusy || vm.exportTask != nil)
                            }
                        } header: { Text("镜 \(i+1) · F\(shot.frames.lowerBound)–F\(shot.frames.upperBound-1)") }
                    }
                    if vm.exportTask == nil {
                        Button("导出当前版本 MP4") {
                            var options = ExportOptions()
                            options.fps = vm.project.fps
                            options.includeAudio = vm.project.audio != nil
                            options.highQualityMP4 = true
                            vm.startExport(options:options)
                            dismiss()
                        }
                        .disabled(vm.chatBusy || vm.renderQueue.isRunning)
                    }
                } else {
                    Text("镜头边界已调整。请在时间轴查看当前剪辑。")
                }
            }
            .navigationTitle("镜头审阅")
            .onAppear { deliveryReport = vm.lastFilmDeliveryReport() }
            .sheet(isPresented:Binding(get:{ motionShot != nil },set:{ if !$0 { closeMotion() } })) {
                NavigationStack {
                    Form {
                        if let motion {
                            ForEach(motion.evidence,id:\.self) { Text($0).font(.caption) }
                            ForEach(motion.before.indices,id:\.self) { i in
                                HStack {
                                    motionFrame(motion.before[i],label:"调整前")
                                    motionFrame(motion.after[i],label:"返修预览")
                                }
                            }
                            Button("应用这次返修") {
                                do { try vm.applyFilmMotionReview(motion); closeMotion() }
                                catch { motionFailure = error.localizedDescription }
                            }
                        } else {
                            TextField("描述这一镜的动作，例如让主角抬手后收回",text:$motionGoal,axis:.vertical)
                                .disabled(motionTask != nil)
                            if motionTask != nil {
                                ProgressView("正在生成并检查动作")
                            } else if let i = motionShot {
                                Button("生成返修预览") {
                                    motionFailure = nil
                                    motionTask = Task {
                                        defer { motionTask = nil }
                                        do {
                                            let draft = try await vm.prepareFilmMotionReview(i,goal:motionGoal)
                                            if !Task.isCancelled { motion = draft }
                                        } catch {
                                            if !Task.isCancelled { motionFailure = error.localizedDescription }
                                        }
                                    }
                                }
                                .disabled(motionGoal.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                            }
                        }
                        if let motionFailure { Text(motionFailure).foregroundStyle(.red) }
                    }
                    .navigationTitle("第 \((motionShot ?? 0)+1) 镜动作")
                    .toolbar {
                        ToolbarItem(placement:.cancellationAction) { Button("关闭") { closeMotion() } }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
            }
            .confirmationDialog("调整这一镜的构图？",isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } })) {
                if let i = pending {
                    Button("应用构图修正") {
                        pending = nil
                        Task { await vm.repairInstalledFilmShot(i) }
                    }
                }
                Button("取消",role:.cancel) { pending = nil }
            }
        }
    }

    private func closeMotion() {
        motionTask?.cancel()
        motionShot = nil
        motion = nil
    }

    private func motionFrame(_ data:Data,label:String) -> some View {
        VStack(alignment:.leading) {
            Text(label).font(.caption)
            if let frame = UIImage(data:data) {
                Image(uiImage:frame).resizable().scaledToFit()
            }
        }
        .frame(maxWidth:.infinity)
    }
}


private struct FilmSeriesWorkbench: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var outline: FilmEpisodePlan?
    @State private var progress: FilmSeriesProgress?
    @State private var combine = true
    @State private var job: Task<Void,Never>?
    @State private var planning = false
    @State private var problem: String?

    init(initialText:String) { _text = State(initialValue:initialText) }

    var body: some View {
        NavigationStack {
            List {
                if job == nil {
                    Section("原稿") {
                        TextEditor(text:$text)
                            .frame(minHeight:150)
                            .onChange(of:text) { _,_ in outline = nil }
                        Button("按章节和剧情断点分集") { prepare() }
                            .disabled(planning || text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        if planning { ProgressView() }
                    }
                }
                if let outline {
                    Section("分集预览") {
                        ForEach(outline.episodes.indices,id:\.self) { i in
                            let episode = outline.episodes[i]
                            VStack(alignment:.leading,spacing:4) {
                                Text(episode.title)
                                Text("预计 \(episode.seconds) 秒 · "+String(episode.body.prefix(96)))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if outline.episodes.count > 1 {
                            Toggle("同时合成完整 MP4",isOn:$combine)
                                .accessibilityIdentifier("chat.series.combine")
                        }
                        Text("确认后逐集调用云端模型，可能产生费用。合片在本机完成，保留分集视频和可编辑工程。")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("确认并生成 \(outline.episodes.count) 集") { run(outline) }
                            .disabled(job != nil || vm.chatBusy)
                    }
                }
                if let progress {
                    Section("制作进度") {
                        Text("\(progress.deliveries.filter { !$0.reviewPending }.count) / \(progress.plan.episodes.count) 集已核验")
                        if let digest=progress.combinedDigest, let movie = vm.filmSeriesMovie(progress), progress.plan.episodes.count > 1 {
                            ShareLink(item:ReviewedSeriesArtifact(url:movie,digest:digest,movie:true),preview:SharePreview(movie.lastPathComponent)) { Label("分享完整动画",systemImage:"square.and.arrow.up") }
                                .accessibilityIdentifier("chat.series.shareMovie")
                        }
                        if job != nil {
                            if progress.combine == true && progress.deliveries.filter({ !$0.reviewPending }).count == progress.plan.episodes.count {
                                ProgressView("核验分集并合成整片…")
                            } else {
                                ProgressView(value:vm.filmAgent.progress ?? 0)
                                if !vm.filmAgent.status.isEmpty { Text(vm.filmAgent.status).font(.caption) }
                            }
                            Button("暂停本次制作",role:.cancel) { job?.cancel() }
                        } else if !progress.finished {
                            Button("从上一集或中断位置继续") { run(nil) }.disabled(vm.chatBusy)
                        } else if progress.deliveries.contains(where:{ $0.reviewPending }) {
                            Button("本机复检已存分集") { run(nil,localRecheck:progress.plan.id) }.disabled(vm.chatBusy)
                        } else if progress.plan.episodes.count > 1 && vm.filmSeriesMovie(progress) == nil {
                            Button("用现有分集合成整片") { run(nil,localJoin:progress.plan.id) }
                                .disabled(vm.chatBusy)
                        }
                        ForEach(progress.deliveries,id:\.episode) { delivery in
                            if progress.plan.episodes.indices.contains(delivery.episode) {
                                VStack(alignment:.leading,spacing:8) {
                                    Button(progress.plan.episodes[delivery.episode].title) {
                                        vm.openDocument(id:delivery.document);dismiss()
                                    }.disabled(job != nil)
                                    if delivery.reviewPending {
                                        Text("本集尚未核验；继续后将本机复检，必要时从已保存工程重新导出")
                                            .font(.caption).foregroundStyle(.orange)
                                    } else if delivery.requiresAttention {
                                        let numbers=(delivery.reviewShots ?? []).map(String.init).joined(separator:"、")
                                        Text(numbers.isEmpty ? "本集待复核" : "待复核 · 第 "+numbers+" 镜")
                                            .font(.caption).foregroundStyle(.orange)
                                        if let note = delivery.reviewNote {
                                            Text(note).font(.caption).foregroundStyle(Theme.secondary)
                                        }
                                    } else {
                                        Text("本机交付核验通过").font(.caption).foregroundStyle(Theme.secondary)
                                    }
                                    HStack {
                                        if let digest=delivery.movieDigest, let video = vm.filmSeriesArtifact(delivery,in:progress,movie:true) {
                                            ShareLink(item:ReviewedSeriesArtifact(url:video,digest:digest,movie:true),preview:SharePreview(video.lastPathComponent)) { Label("视频",systemImage:"film") }
                                        }
                                        if let digest=delivery.packageDigest, let pack = vm.filmSeriesArtifact(delivery,in:progress,movie:false) {
                                            ShareLink(item:ReviewedSeriesArtifact(url:pack,digest:digest,movie:false),preview:SharePreview(pack.lastPathComponent)) { Label("工程包",systemImage:"shippingbox") }
                                        }
                                    }.buttonStyle(.borderless)
                                }
                            }
                        }
                        ForEach(progress.masters.indices,id:\.self) { i in
                            Button("打开第 \(i+1) 卷母时间轴") { vm.openDocument(id:progress.masters[i]);dismiss() }
                                .disabled(job != nil)
                        }
                        if !progress.oversized.isEmpty {
                            Text("这些集的独立工程包已交付，超出母时间轴的单源容量：\(progress.oversized.joined(separator:"、"))。")
                                .font(.caption)
                        }
                    }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            .navigationTitle("长篇自动分集")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() }.disabled(job != nil) }
            }
            .interactiveDismissDisabled(job != nil)
            .onAppear {
                progress = vm.filmSeriesProgress()
                if !text.isEmpty, outline == nil, !planning, job == nil { prepare() }
            }
            .onDisappear { job?.cancel() }
        }
    }

    private func prepare() {
        let input = text
        planning = true
        problem = nil
        Task {
            defer { planning = false }
            let parsed = await Task.detached { Result { try FilmEpisodePlan(input) } }.value
            guard text == input else { return }
            switch parsed {
            case .success(let plan): outline = plan
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }

    private func run(_ selected:FilmEpisodePlan?,localJoin:UUID? = nil,localRecheck:UUID? = nil) {
        problem = nil
        outline = nil
        job = Task {
            defer { job = nil }
            do {
                try await vm.runFilmSeries(plan:selected,combine:combine,localJoin:localJoin,localRecheck:localRecheck) { progress = $0 }
            } catch {
                if !(error is CancellationError) { problem = error.localizedDescription }
                progress = vm.filmSeriesProgress()
            }
        }
    }
}

@MainActor private struct PortraitFinishComparison:View {
    @EnvironmentObject var vm:AppModel
    let ticket:ArtStudio.PortraitComparison
    @State private var newer=true
    @State private var materialIndex=0
    private var current:Bool {vm.docID==ticket.document && vm.documentEpoch==ticket.epoch && vm.activeChatSessionID==ticket.task && vm.revision==ticket.revision && vm.filmConfigurationID==ticket.config}
    var body:some View {
        NavigationStack {
            ScrollView {
                if current {
                    VStack(alignment:.leading,spacing:12) {
                        if let fabrics=ticket.fabrics {
                            Text("左：原版　右：候选 · 缩略比稿").font(.headline)
                            if let thumb=UIImage(data:ticket.overview) {
                                Image(uiImage:thumb).resizable().interpolation(.none).frame(width:180,height:120).accessibilityLabel("原版与候选全身缩略并排")
                            }
                            Text("先看整身的主次，再切到材质看原尺寸线色。").font(.caption)
                            Picker("查看范围",selection:$materialIndex) {
                                Text("全身").tag(0)
                                ForEach(fabrics.indices,id:\.self) {i in Text(fabrics[i].name).tag(i+1)}
                            }.pickerStyle(.segmented)
                        } else {Text(ticket.focus.name+" · 原尺寸局部").font(.headline)}
                        Picker("同位置对照",selection:$newer) {Text("修前").tag(false);Text("修后").tag(true)}.pickerStyle(.segmented)
                        if let fabrics=ticket.fabrics {
                            let swatch=fabrics.indices.contains(materialIndex-1) ? fabrics[materialIndex-1]:nil
                            let data=newer ? (swatch?.after ?? ticket.after):(swatch?.before ?? ticket.before)
                            if let img=UIImage(data:data) {
                                Image(uiImage:img).resizable().scaledToFit().frame(maxHeight:440)
                                    .accessibilityLabel((swatch?.name ?? "全身")+(newer ? "候选":"原版"))
                            }
                            Text("本机核对了面部、轮廓、结构和每组衣料的可见变化。整体主次、光色与材质是否更美，由你判断。两版都来自本任务原创母版，不含后来的手工改稿。").font(.caption)
                        } else {
                        if let img=UIImage(data:newer ? ticket.after:ticket.before) {
                            Image(uiImage:img).resizable().aspectRatio(1,contentMode:.fit).accessibilityLabel(newer ? "修后同位置局部":"修前同位置局部")
                        }
                        Text("修后全图").font(.headline)
                        if let img=UIImage(data:ticket.overview) {Image(uiImage:img).resizable().scaledToFit().frame(maxHeight:240)}
                        Text("本机只核对笔迹是否看得见、有没有画出指定色面。哪一版神态、线色更合适，由你决定。").font(.caption)
                        }
                        Button(ticket.fabrics == nil ? "另存修后可编辑人物原画":"另存候选全身材质版"){vm.finishPortrait(ticket.id,save:true)}.buttonStyle(.borderedProminent)
                        Button(ticket.fabrics == nil ? "保留原版，不保存这次精描":"保留原版，不保存材质候选"){vm.finishPortrait(ticket.id,save:false)}
                    }.padding()
                } else {Text("来源工程或任务已变更，这组对照不再适用。").padding()}
            }.navigationTitle(ticket.fabrics == nil ? "人物近景对照":"全身材质与光色比稿")
        }
    }
}
