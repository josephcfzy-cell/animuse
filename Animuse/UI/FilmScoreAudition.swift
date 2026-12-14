import SwiftUI
import AVFoundation

/// Optional, user-initiated audition of the local score only. Never switches a
/// shared audio session or changes playback/voice state in the current document.
@MainActor
struct FilmScoreAudition: View {
    let draft: ShortFilmDraft
    let shotIndex: Int
    let suspended: Bool
    @EnvironmentObject private var vm: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var task: Task<Void, Never>?
    @State private var token = UUID()
    @State private var player: AVAudioPlayer?
    @State private var failed = false

    private var available: Bool {
        !suspended && scenePhase == .active && !vm.isPlaying && !vm.isRecording &&
            vm.recorder == nil && !vm.chatBusy && !vm.isPlanning && !vm.filmInstallationInProgress &&
            vm.exportTask == nil && !AudioCaptureSession.isActive && draft.shots.indices.contains(shotIndex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                if task == nil { start() } else { stop() }
            } label: {
                Label(task == nil ? "试听第 \(shotIndex + 1) 镜配乐" : (player == nil ? "取消准备" : "停止试听"),
                      systemImage: task == nil ? "play.circle" : "stop.circle")
                    .frame(minHeight: 36)
            }
            .buttonStyle(.bordered)
            .disabled(task == nil && !available)
            .accessibilityIdentifier("film.scoreAudition")
            Text(failed ? "暂时无法试听，请检查设备音频或重新选择镜头。"
                 : (vm.isPlaying ? "请先暂停当前工程，再试听。" : "仅本机配乐与环境声，最多 4 秒。不合成旁白。"))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .onChange(of: draft) { _, _ in stop() }
        .onChange(of: shotIndex) { _, _ in stop() }
        .onChange(of: available) { _, ready in if !ready { stop() } }
        .onDisappear { stop() }
    }

    private func stop() {
        token = UUID()
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        failed = false
    }

    private func start() {
        guard available, task == nil else { return }
        let id = UUID()
        token = id
        failed = false
        task = Task { @MainActor in
            defer {
                if token == id {
                    player?.stop()
                    player = nil
                    task = nil
                }
            }
            do {
                let bytes = try await FilmScoreClip.render(draft: draft, shotIndex: shotIndex)
                try Task.checkCancellation()
                guard token == id, available else { return }
                let audio = try AVAudioPlayer(data: bytes)
                guard audio.play() else { throw CocoaError(.fileReadUnknown) }
                player = audio
                while audio.isPlaying && available && token == id {
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
            } catch {
                if token == id && !Task.isCancelled { failed = true }
            }
        }
    }
}
