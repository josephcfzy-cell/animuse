import SwiftUI
import AVFoundation

/// The stored credential is never copied into an editor or the system pasteboard.
/// Opening the screen, editing the voice, and saving are all offline operations.
@MainActor
struct MiMoVoiceSettings: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var enteringKey: Bool
    @State private var replacement = ""
    @State private var voice = "冰糖"
    @State private var message: String?
    @State private var failed = false
    @State private var editingVersion: UUID?
    @State private var deleteRequest: UUID?
    @State private var discardRequest = false
    @State private var auditionRequest: AuditionRequest?
    @State private var auditionID = UUID()
    @State private var auditionTask: Task<Void, Never>?
    @State private var player: AVAudioPlayer?
    @State private var cachedClip: Data?

    private struct AuditionRequest: Equatable {
        let configuration: UUID
        let voice: String
        let phrase: String
    }

    // A replay can only use local audio. Losing the clip can never start a paid request.
    private enum Audition {
        case replay(Data)
        case synthesize(AuditionRequest)
    }

    private var selectedRequest: AuditionRequest {
        AuditionRequest(configuration: vm.miMoConfigurationVersion, voice: voice, phrase: phrase)
    }
    private var configured: Bool { !vm.miMoAPIKey.isEmpty }
    private var dirty: Bool { !replacement.isEmpty || voice != vm.miMoVoice }
    private var trimmed: String { replacement.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var usesTokenPlan: Bool {
        let key = trimmed.lowercased()
        return key.hasPrefix("tp-") || key.hasPrefix("ttp-")
    }
    private var running: Bool { auditionTask != nil }
    private var canSave: Bool {
        editingVersion == vm.miMoConfigurationVersion && dirty && !running && !usesTokenPlan &&
            (replacement.isEmpty ? configured : !trimmed.isEmpty)
    }
    private var canAudition: Bool {
        editingVersion == vm.miMoConfigurationVersion && configured && replacement.isEmpty &&
            !AudioCaptureSession.isActive && !vm.isRecording && vm.recorder == nil && !running
    }
    private var phrase: String {
        ["Mia", "Chloe", "Milo", "Dean"].contains(voice)
            ? "Look, the little star found its way home."
            : "看，那颗小星星，找到回家的路了。"
    }

    @ViewBuilder private var settingsScreen: some View {
        NavigationStack {
            Form {
                credentialSection
                voiceSection
                if let message {
                    Section {
                        Label(message, systemImage: failed ? "exclamationmark.circle" : "checkmark.circle")
                            .font(.footnote).foregroundStyle(failed ? Theme.red : Theme.green)
                            .accessibilityIdentifier("mimo.status")
                    }
                }
                if configured {
                    Section {
                        Button("删除本机密钥", role: .destructive) { deleteRequest = vm.miMoConfigurationVersion }
                            .disabled(running)
                            .accessibilityIdentifier("mimo.remove")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("小米 MiMo 配音")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回") {
                        if dirty { discardRequest = true } else { dismiss() }
                    }.accessibilityIdentifier("mimo.close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("mimo.save")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { enteringKey = false }
                }
            }
        }
    }

    @ViewBuilder private var observedSettings: some View {
        settingsScreen
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(dirty || running)
        .onAppear {
            voice = vm.miMoVoice
            editingVersion = vm.miMoConfigurationVersion
        }
        .onChange(of: voice) { _, _ in clearAudition(); message = nil }
        .onChange(of: replacement) { _, value in
            if !value.isEmpty { clearAudition(); message = nil }
        }
        .onChange(of: vm.miMoConfigurationVersion) { _, version in
            clearAudition()
            deleteRequest = nil
            if version != editingVersion {
                replacement = ""
                voice = vm.miMoVoice
                editingVersion = version
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { clearAudition(); deleteRequest = nil; replacement = "" }
        }
        .onDisappear { clearAudition(); replacement = "" }
    }

    var body: some View {
        observedSettings
        .alert("删除小米配音密钥？", isPresented: Binding(
            get: { deleteRequest != nil }, set: { if !$0 { deleteRequest = nil } }
        ), presenting: deleteRequest) { version in
            Button("删除", role: .destructive) { removeKey(version: version) }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("仅删除这台设备上的小米密钥，不影响已有工程或分镜模型。") }
        .alert("放弃未保存的更改？", isPresented: $discardRequest) {
            Button("放弃并返回", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .alert("向小米请求一次试听？", isPresented: Binding(
            get: { auditionRequest != nil }, set: { if !$0 { auditionRequest = nil } }
        ), presenting: auditionRequest) { request in
            Button("请求试听") { audition(.synthesize(request)) }
            Button("取消", role: .cancel) {}
        } message: { request in
            Text("音色：\(request.voice)\n“\(request.phrase)”\n只发送这句示例，不发送你的分镜。可能消耗小米 API 额度。")
        }
    }

    private var credentialSection: some View {
        Section {
            LabeledContent("模型", value: MiMoTTS.model)
            LabeledContent("API Key", value: configured ? "已保存" : "未设置")
                .accessibilityIdentifier("mimo.keyStatus")
            SecureField(configured ? "更换密钥（留空保留原密钥）" : "输入小米 MiMo API Key", text: $replacement)
                .focused($enteringKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.done)
                .privacySensitive()
                .disabled(running)
                .accessibilityIdentifier("mimo.key")
            if usesTokenPlan {
                Label("这是 Token Plan 套餐密钥，请换用普通 API Key。", systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(Theme.red)
                    .accessibilityIdentifier("mimo.planUnsupported")
            }
        } header: {
            Text("小米 MiMo 开放平台")
        } footer: {
            Text("请使用小米开放平台普通 API Key，当前不支持 Token Plan 套餐密钥。密钥只保存在本机钥匙串，与分镜模型密钥分开。保存不会联网或自动启用云端配音。")
        }
    }

    private var voiceSection: some View {
        Section {
            Picker("预置音色", selection: $voice) {
                ForEach(MiMoTTS.voices, id: \.self) { id in
                    Text(Self.voiceName(id)).tag(id)
                }
            }
            .disabled(running)
            .accessibilityIdentifier("mimo.voice")
            Text("“\(phrase)”").font(.subheadline).foregroundStyle(.secondary)
            if running {
                Button {
                    clearAudition(keepClip: true)
                    message = nil
                } label: {
                    Label(player == nil ? "停止请求" : "停止试听", systemImage: "stop.circle")
                }
                .accessibilityIdentifier("mimo.stop")
            } else {
                Button {
                    if let cachedClip { audition(.replay(cachedClip)) }
                    else { auditionRequest = selectedRequest }
                } label: {
                    Label(cachedClip == nil ? "试听示例" : "重播本次试听", systemImage: "play.circle")
                }
                .disabled(!canAudition)
                .accessibilityIdentifier("mimo.audition")
            }
        } header: {
            Text("声音")
        } footer: {
            Text("先保存密钥，再单独试听。可切换音色试听，点保存后用于新配音。试听只保留在本页，重播不重新请求。")
        }
    }

    static func voiceName(_ id: String) -> String {
        switch id {
        case "mimo_default": return "平台默认（随地区变化）"
        case "冰糖", "茉莉": return id + " · 中文女声"
        case "苏打", "白桦": return id + " · 中文男声"
        case "Mia", "Chloe": return id + " · 英文女声"
        case "Milo", "Dean": return id + " · 英文男声"
        default: return id
        }
    }

    private func save() {
        guard canSave else { return }
        enteringKey = false
        let value = replacement.isEmpty ? vm.miMoAPIKey : trimmed
        guard !value.isEmpty, vm.saveMiMoSettings(apiKey: value, voice: voice) else {
            failed = true
            message = "保存失败。请检查密钥内容及本机钥匙串。"
            return
        }
        editingVersion = vm.miMoConfigurationVersion
        replacement = ""
        failed = false
        message = "已保存。可在 AI 短片的声音选项中选择小米 MiMo。"
    }

    private func removeKey(version: UUID) {
        guard version == vm.miMoConfigurationVersion, version == editingVersion, !running else { return }
        clearAudition()
        guard vm.saveMiMoSettings(apiKey: "", voice: vm.miMoVoice) else {
            failed = true
            message = "未能删除本机密钥，请重试。"
            return
        }
        editingVersion = vm.miMoConfigurationVersion
        replacement = ""
        voice = vm.miMoVoice
        failed = false
        message = "本机密钥已删除。"
    }

    private func clearAudition(keepClip: Bool = false) {
        auditionRequest = nil
        auditionID = UUID()
        auditionTask?.cancel()
        auditionTask = nil
        player?.stop()
        player = nil
        if !keepClip { cachedClip = nil }
    }

    private func audition(_ action: Audition) {
        guard canAudition, scenePhase == .active else { return }
        let id = UUID(), selection = selectedRequest
        if case .synthesize(let approval) = action, selection != approval { return }
        auditionID = id
        message = nil
        auditionTask = Task { @MainActor in
            defer {
                if auditionID == id {
                    player?.stop()
                    player = nil
                    auditionTask = nil
                }
            }
            do {
                let clip: Data
                switch action {
                case .replay(let data):
                    clip = data
                case .synthesize(let approval):
                    try Task.checkCancellation()
                    guard auditionID == id, scenePhase == .active, approval == selectedRequest,
                          replacement.isEmpty, !AudioCaptureSession.isActive else { return }
                    let samples = try await MiMoTTS.synthesize(text: approval.phrase, apiKey: vm.miMoAPIKey,
                                                             voice: approval.voice, sampleRate: ShortFilmAudio.sampleRate)
                    try Task.checkCancellation()
                    clip = try await Self.wav(samples)
                }
                try Task.checkCancellation()
                guard auditionID == id, scenePhase == .active, selection == selectedRequest,
                      !AudioCaptureSession.isActive, !vm.isRecording, vm.recorder == nil else { return }
                let audio = try AVAudioPlayer(data: clip)
                cachedClip = clip
                guard audio.play() else { throw CocoaError(.fileReadUnknown) }
                player = audio
                while audio.isPlaying && !AudioCaptureSession.isActive {
                    try await Task.sleep(nanoseconds: 150_000_000)
                }
            } catch {
                guard auditionID == id, !Task.isCancelled else { return }
                failed = true
                message = (error as? MiMoTTS.Failure)?.errorDescription ?? "无法播放试听，请检查设备音频。未自动重试。"
            }
        }
    }

    /// Write only the fixed example, not project data, and unlink it before playback.
    nonisolated private static func wav(_ samples: [Float]) async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try VoiceSamples.writeWAV(url, samples: samples, sampleRate: ShortFilmAudio.sampleRate)
        try Task.checkCancellation()
        return try Data(contentsOf: url)
    }
}
