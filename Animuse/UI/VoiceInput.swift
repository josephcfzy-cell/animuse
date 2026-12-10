import Foundation
import AVFoundation
import Speech

/// Push-to-talk: holds the microphone, transcribes live into the request box, sends when the user stops.
@MainActor
final class VoiceInput: ObservableObject {
    @Published var isListening = false
    @Published var denied = false

    private let engine = AVAudioEngine()
    private var recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var onText: (@MainActor (String) -> Void)?
    private var onFinal: (@MainActor (String) -> Void)?

    func start(onText: @escaping @MainActor (String) -> Void, onFinal: @escaping @MainActor (String) -> Void) {
        guard !isListening, let recognizer, recognizer.isAvailable else { denied = true; return }
        self.onText = onText
        self.onFinal = onFinal
        denied = false
        Task { @MainActor in
            let speechOK = await Self.requestSpeechAuthorization()
            let micOK = await AVAudioApplication.requestRecordPermission()
            guard speechOK, micOK else {
                self.stop()
                self.denied = true
                return
            }
            self.begin(recognizer: recognizer)
        }
    }

    private static func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in cont.resume(returning: status == .authorized) }
        }
    }

    private func begin(recognizer: SFSpeechRecognizer) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { stop(); denied = true; return }
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = false }
            request = req
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak req] buffer, _ in req?.append(buffer) }
            engine.prepare()
            try engine.start()
            isListening = true
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let final = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor in self?.deliver(text: text, isFinal: final, failed: failed) }
            }
        } catch {
            stop()
            denied = true
        }
    }

    private func deliver(text: String?, isFinal: Bool, failed: Bool) {
        if let t = text, !t.isEmpty { onText?(t) }
        if isFinal, let t = text, !t.isEmpty {
            stop()
            onFinal?(t)
            return
        }
        if failed { stop() }
    }

    func stop() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        if isListening {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        isListening = false
    }
}

