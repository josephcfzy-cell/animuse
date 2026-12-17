import AVFoundation
import Combine
import Speech
import UIKit

/// Only the current turn may edit the draft. Stopping requests a final result;
/// cancelling (navigation, background, manual send) never submits a partial result.
@MainActor
final class VoiceInput: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var isPreparing = false
    @Published private(set) var isFinishing = false
    @Published private(set) var denied = false
    @Published private(set) var errorMessage: String?

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var session: AudioCaptureSession?
    private var turn: UUID?
    private var pending: Task<Void, Never>?
    private var tapInstalled = false
    private var onText: (@MainActor (String) -> Void)?
    private var onFinal: (@MainActor (String) -> Void)?

    func clearError() { if errorMessage != nil { errorMessage = nil } }

    func start(onText: @escaping @MainActor (String) -> Void, onFinal: @escaping @MainActor (String) -> Void) {
        guard turn == nil else { return }
        errorMessage = nil
        denied = false
        guard let recognizer, recognizer.isAvailable else { fail("语音识别暂不可用，请改用文字输入。"); return }
        guard !AudioCaptureSession.isActive else { fail(LipSyncError.microphoneBusy.localizedDescription); return }
        let id = UUID()
        turn = id
        isPreparing = true
        self.onText = onText
        self.onFinal = onFinal
        pending = Task { @MainActor [weak self] in
            let speechOK = await PhonemeLipSync.requestAuthorization()
            guard self?.turn == id, !Task.isCancelled else { return }
            guard speechOK else { self?.fail("请在系统设置中允许语音识别，或改用文字输入。", denied: true); return }
            let micOK = await AVAudioApplication.requestRecordPermission()
            guard let self, self.turn == id, !Task.isCancelled else { return }
            guard micOK else { self.fail("请在系统设置中允许麦克风访问，或改用文字输入。", denied: true); return }
            self.pending = nil
            self.begin(recognizer: recognizer, id: id)
        }
    }

    private func begin(recognizer: SFSpeechRecognizer, id: UUID) {
        do {
            guard recognizer.isAvailable else { throw LipSyncError.speechUnavailable }
            session = try AudioCaptureSession(measurement: true) { [weak self] in
                guard self?.turn == id else { return }
                self?.fail("录音已中断，草稿未发送。")
            }
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw LipSyncError.noInput }
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            req.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            request = req
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak req] buffer, _ in req?.append(buffer) }
            tapInstalled = true
            engine.prepare()
            try engine.start()
            isPreparing = false
            isListening = true
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                let final = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor in self?.deliver(id: id, text: text, isFinal: final, failed: failed) }
            }
        } catch is CancellationError {
            cancel()
        } catch {
            fail("语音输入启动失败：\(error.localizedDescription)")
        }
    }

    private func deliver(id: UUID, text: String?, isFinal: Bool, failed: Bool) {
        guard turn == id else { return }
        guard UIApplication.shared.applicationState != .background else { cancel(); return }
        if isFinal, let text, !text.isEmpty {
            let submit = onFinal
            cancel()
            submit?(text)
        } else if failed || isFinal {
            fail("未能完成语音识别，草稿未发送。")
        } else if let text, !text.isEmpty {
            onText?(text)
        }
    }

    private func fail(_ message: String, denied: Bool = false) {
        cancel()
        self.denied = denied
        errorMessage = message
    }

    private func releaseInput() {
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        request = nil
        session?.close()
        session = nil
        isListening = false
    }

    func stop() {
        if isPreparing { cancel(); return }
        guard let id = turn, isListening else { return }
        isFinishing = true
        releaseInput()
        task?.finish()
        pending = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 4_000_000_000) } catch { return }
            guard self?.turn == id else { return }
            self?.fail("语音识别超时，请检查草稿后手动发送。")
        }
    }

    func cancel() {
        guard turn != nil || pending != nil || task != nil || tapInstalled ||
              session != nil || isPreparing || isListening || isFinishing else { return }
        turn = nil
        pending?.cancel()
        pending = nil
        releaseInput()
        task?.cancel()
        task = nil
        onText = nil
        onFinal = nil
        isPreparing = false
        isFinishing = false
    }
}
