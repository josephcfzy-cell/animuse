import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// The whole interface: the stage, a one-line request box, and the assistant's reply.
struct ChatView: View {
    @EnvironmentObject var vm: AppModel
    @StateObject private var voice = VoiceInput()
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var showFile = false
    @State private var fileTypes: [UTType] = [.image]
    @State private var fileAllowsMany = false
    @State private var fileKind = "psd"
    @State private var pinchBase = 1.0
    @State private var pinching = false
    @State private var rotationBase = 0.0
    @State private var rotating = false
    @State private var panBase: Vec2?
    @State private var panScale: Double = 1
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            stage
            VStack(spacing: 0) {
                topBar
                Spacer()
                centerHint
                Spacer()
                bottomBar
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
        .task { await vm.runPreviewIfRequested() }
        .sheet(isPresented: $vm.showOnboarding, onDismiss: { vm.onboardingSeen = true }) {
            OnboardingSheet { vm.onboardingSeen = true }.environmentObject(vm)
        }
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-debug-dump") else { return }
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            vm.debugDump()
        }
        .sheet(isPresented: $vm.showChatSettings, onDismiss: { vm.resumeAfterSettings() }) { ChatSettingsSheet().environmentObject(vm) }
        .sheet(isPresented: $vm.showChatLog) { ChatLogSheet().environmentObject(vm) }
        .sheet(isPresented: $vm.showChatProjects) { DocumentSheet().environmentObject(vm) }
        .sheet(isPresented: $vm.showDiagLog) { DiagLogSheet().environmentObject(vm) }
        .fullScreenCover(isPresented: $vm.showAdvanced) {
            ContentView().environmentObject(vm)
        }
        .onChange(of: vm.chatImportKind) { _, kind in
            guard !kind.isEmpty else { return }
            fileKind = kind
            switch kind {
            case "image":
                photoItem = nil
                showPhotos = true
            case "psd":
                fileTypes = [UTType(filenameExtension: "psd") ?? .data]; fileAllowsMany = false; showFile = true
            case "video":
                fileTypes = [.movie, .video]; fileAllowsMany = false; showFile = true
            case "audio":
                fileTypes = [.audio]; fileAllowsMany = false; showFile = true
            case "sequence":
                fileTypes = [.image]; fileAllowsMany = true; showFile = true
            case "svg":
                fileTypes = [UTType.svg]; fileAllowsMany = false; showFile = true
            default:
                break
            }
            vm.chatImportKind = ""
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    if let data, let img = UIImage(data: data) { vm.chatImportedImage(img) }
                    photoItem = nil
                }
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .fileImporter(isPresented: $showFile, allowedContentTypes: fileTypes, allowsMultipleSelection: fileAllowsMany) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            if fileKind == "sequence" {
                vm.importSequence(urls: urls, hold: 2)
                vm.assistantNote("序列帧加进来了，按文件名顺序播放。")
            } else if let url = urls.first {
                vm.chatImportedFile(kind: fileKind, url: url)
            }
        }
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
                    let st = vm.viewState(pose: vm.pose, size: geo.size)
                    if panBase == nil { panBase = vm.viewCenter ?? st.center; panScale = st.scale }
                    let base = panBase ?? .zero
                    vm.viewCenter = Vec2(base.x - Double(v.translation.width) / panScale,
                                         base.y - Double(v.translation.height) / panScale)
                }
                .onEnded { _ in panBase = nil })
            .clipped()
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 10) {
            Circle().fill(vm.chatBusy ? Theme.accent : Theme.green).frame(width: 8, height: 8)
            Text(vm.documentName.isEmpty ? "Animuse" : vm.documentName)
                .font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if vm.exportProgress != nil { ProgressView(value: vm.exportProgress ?? 0).frame(width: 54) }
            if let url = vm.exportResult {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text).frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            glass("arrow.uturn.backward", disabled: !vm.history.canUndo || vm.chatBusy) { vm.undo() }
            glass("arrow.uturn.forward", disabled: !vm.history.canRedo || vm.chatBusy) { vm.redo() }
            glass("slider.horizontal.3") { vm.pause(); vm.showAdvanced = true }
            glass("gearshape") { vm.openSettings() }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    private func glass(_ icon: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain).disabled(disabled).opacity(disabled ? 0.35 : 1)
        .accessibilityIdentifier("chat." + icon)
    }

    @ViewBuilder private var centerHint: some View {
        if vm.chatMessages.isEmpty && !vm.chatBusy && vm.previewScenario == nil {
            VStack(spacing: 10) {
                Image(systemName: "sparkles").font(.system(size: 34)).foregroundStyle(Theme.accent)
                Text("说一句话，角色就会动").font(.title2.weight(.semibold)).foregroundStyle(Theme.text)
                Text("比如：挥挥手，然后跳两下").font(.subheadline).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 28).padding(.vertical, 26)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 40)
            .allowsHitTesting(false)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if vm.chatBusy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在制作…").font(.footnote).foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
            } else if vm.showReplyCard, let last = vm.chatMessages.last, last.role == .assistant {
                replyCard(last.text).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.suggestions, id: \.self) { suggestion in
                        Button { Task { await vm.sendChat(suggestion) } } label: {
                            Text(suggestion).font(.footnote).foregroundStyle(Theme.text)
                                .padding(.horizontal, 13).padding(.vertical, 8)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("chat.chip." + suggestion)
                    }
                }
                .padding(.horizontal, 2)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("描述你想要的动画…", text: $vm.chatDraft, axis: .vertical)
                    .accessibilityIdentifier("chat.input")
                    .lineLimit(1...5).font(.body).foregroundStyle(Theme.text)
                    .focused($inputFocused).submitLabel(.send)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .onSubmit { Task { await vm.sendChat(vm.chatDraft) } }
                Button { toggleVoice() } label: {
                    Image(systemName: voice.isListening ? "waveform" : "mic.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(voice.isListening ? Theme.red : Theme.text)
                        .frame(width: 44, height: 44).background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chat.mic")
                Button { Task { await vm.sendChat(vm.chatDraft) } } label: {
                    Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 44, height: 44).background(Theme.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chat.send")
                .disabled(vm.chatBusy || vm.chatDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(vm.chatBusy || vm.chatDraft.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: vm.chatBusy)
        .animation(.easeInOut(duration: 0.22), value: vm.showReplyCard)
        .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 8)
        .background(LinearGradient(colors: [Theme.background.opacity(0), Theme.background.opacity(0.92)], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false))
    }

    private func replyCard(_ text: String) -> some View {
        Button { vm.showChatLog = true } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent).padding(.top, 2)
                Text(text).font(.footnote).foregroundStyle(Theme.text).multilineTextAlignment(.leading).lineLimit(6)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up").font(.caption2).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Voice

    private func toggleVoice() {
        if voice.isListening {
            voice.stop()
            if !vm.isPlaying { vm.play() }
            return
        }
        inputFocused = false
        vm.pause()
        voice.start { partial in vm.chatDraft = partial } onFinal: { final in
            vm.chatDraft = final
            if !vm.isPlaying { vm.play() }
            Task { await vm.sendChat(final) }
        }
    }
}

/// Settings: which brain answers, the cloud key, projects, and the door to the manual editor.
struct ChatSettingsSheet: View {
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
                    Button { dismiss(); vm.showChatProjects = true } label: { Label("我的工程", systemImage: "folder") }
                    Button { vm.saveCurrentDocument() } label: { Label("保存", systemImage: "tray.and.arrow.down") }
                    Button { vm.pause(); vm.pendingAfterSettings = "advanced"; dismiss() } label: {
                        Label("高级模式（手动 K 帧、笔刷、时间轴）", systemImage: "slider.horizontal.3")
                    }
                    Button { vm.pendingAfterSettings = "tour"; dismiss() } label: {
                        Label("新手引导", systemImage: "questionmark.circle")
                    }
                    Button { vm.pendingAfterSettings = "log"; dismiss() } label: {
                        Label("诊断日志", systemImage: "doc.text.magnifyingglass")
                    }
                } header: {
                    Text("工程")
                } footer: {
                    Text("Animuse " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("设置")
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
