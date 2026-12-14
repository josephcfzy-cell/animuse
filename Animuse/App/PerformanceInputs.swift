import Foundation
import ARKit
import AVFoundation
import GameController
import UIKit
import simd

/// One scalar and timestamp, never an unbounded queue of real-time audio
/// buffers. An audio callback cannot retain the controller or its project.
private final class PerformanceMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var last: (Double, Double)?
    func read() -> (Double, Double)? {
        lock.lock(); defer { lock.unlock() }
        return last
    }
    // Install outside MainActor isolation: the callback runs on the audio
    // render thread and must never enqueue a task that retains a PCM buffer.
    func install(on bus: AVAudioInputNode, format: AVAudioFormat) {
        bus.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.process(buffer)
        }
    }
    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        let n = Int(buffer.frameLength)
        var power = 0.0
        for i in 0..<n { let v = Double(samples[i]); power += v*v }
        let rms = sqrt(power / Double(n))
        // Drop the meter update rather than block an audio callback.
        if lock.try() {
            last = (ProcessInfo.processInfo.systemUptime, rms)
            lock.unlock()
        }
    }
}

/// This owner is created only after a local user gesture. No code in an AI
/// planner or a document decoder starts a session, requests access, or sees
/// sensor data. All resources close together on dismissal or interruption.
@MainActor
final class PerformanceInputs {
    enum Failure: LocalizedError {
        case camera, mic, denied, pad, changed, unavailable
        var errorDescription: String? {
            switch self {
            case .camera: return "本机不支持 ARKit 面部追踪，请使用触控排练。"
            case .mic: return "没有可用的麦克风，或其他窗口正在采集声音。"
            case .denied: return "没有获得设备权限。可在系统设置中允许，或改用触控排练。"
            case .pad: return "请先连接支持扩展布局的手柄，再试一次。"
            case .changed: return "追踪对象发生变化。为避免串录，已停止输入。"
            case .unavailable: return "设备信号已中断，未写入工程。"
            }
        }
    }

    private var session: ARSession?
    private var engine: AVAudioEngine?
    private var lease: AudioCaptureSession?
    private var gamepad: GCController?
    private var meter: PerformanceMeter?
    private var roster = FacePerformance.FaceRoster()
    private var faceCount = 1
    var controllerID: ObjectIdentifier? { gamepad.map { ObjectIdentifier($0) } }
    static var faceCapacity: Int {
        canTrackFace ? min(4, ARFaceTrackingConfiguration.supportedNumberOfTrackedFaces) : 0
    }
    static var controllerRoster: [AnyObject] { GCController.controllers().filter { $0.extendedGamepad != nil } }
    static var padCount: Int { controllerRoster.count }
    private var frameTime = -1.0
    private var requested: UUID?
    private var source: FacePerformance.Source?
    private var sawInterruption = false

    static var canTrackFace: Bool { ARFaceTrackingConfiguration.isSupported }
    static var hasPad: Bool { GCController.controllers().contains { $0.extendedGamepad != nil } }

    func open(_ mode: FacePerformance.Source, faces: Int = 1, padIndex: Int = 0) async throws {
        close()
        let token = UUID()
        requested = token
        switch mode {
        case .face:
            guard faces > 0, faces <= Self.faceCapacity else { throw Failure.camera }
            guard await AVCaptureDevice.requestAccess(for: .video) else { throw Failure.denied }
            try checkRequest(token)
            let config = ARFaceTrackingConfiguration()
            faceCount = faces
            config.maximumNumberOfTrackedFaces = faces
            config.providesAudioData = false
            config.isLightEstimationEnabled = false
            config.isWorldTrackingEnabled = false
            let active = ARSession()
            session = active
            active.run(config, options: [.resetTracking, .removeExistingAnchors])
        case .microphone:
            guard !AudioCaptureSession.isActive else { throw Failure.mic }
            guard await AVAudioApplication.requestRecordPermission() else { throw Failure.denied }
            try checkRequest(token)
            do {
                lease = try AudioCaptureSession(measurement: true) { [weak self] in
                    self?.sawInterruption = true
                }
                let engine = AVAudioEngine()
                let bus = engine.inputNode
                let format = bus.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0,
                      format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else { throw Failure.mic }
                let meter = PerformanceMeter()
                meter.install(on: bus, format: format)
                self.meter = meter
                self.engine = engine
                engine.prepare()
                try engine.start()
            } catch {
                close()
                throw error
            }
        case .pad:
            try checkRequest(token)
            let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
            guard pads.indices.contains(padIndex) else { throw Failure.pad }
            gamepad = pads[padIndex]
        case .touch: try checkRequest(token)
        }
        source = mode
    }

    private func checkRequest(_ token: UUID) throws {
        guard requested == token, !Task.isCancelled, UIApplication.shared.applicationState == .active else {
            throw CancellationError()
        }
    }

    func close() {
        requested = nil
        source = nil
        session?.pause()
        session = nil
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil
        lease?.close(); lease = nil
        gamepad = nil; meter = nil
        frameTime = -1; roster = FacePerformance.FaceRoster(); faceCount = 1
        sawInterruption = false
    }

    /// Return nil when no fresh measurement has arrived. The recorder must
    /// never extrapolate a long dropout or silently invent the missing frames.
    func next(touch: FacePerformance.Signal, route: FacePerformance.Route? = nil) throws -> FacePerformance.Signal? {
        if sawInterruption { throw Failure.unavailable }
        switch source {
        case .touch: return touch
        case .microphone:
            guard let engine, engine.isRunning else { throw Failure.unavailable }
            guard let (time,rms) = meter?.read(), time > frameTime else { return nil }
            frameTime = time
            return .envelope(rms: rms, gateDB: route?.microphoneGate ?? -48)
        case .pad:
            guard let gamepad, GCController.controllers().contains(where: { $0 === gamepad }),
                  let pad = gamepad.extendedGamepad else { throw Failure.pad }
            var pressed = Set<AudioArrangement.Dial.Button>()
            if pad.buttonA.isPressed { pressed.insert(.A) }
            if pad.buttonB.isPressed { pressed.insert(.B) }
            if pad.buttonX.isPressed { pressed.insert(.X) }
            if pad.buttonY.isPressed { pressed.insert(.Y) }
            if pad.leftShoulder.isPressed { pressed.insert(.LB) }
            if pad.rightShoulder.isPressed { pressed.insert(.RB) }
            let snapshot = FacePerformance.Controller(
                leftX: Double(pad.leftThumbstick.xAxis.value), leftY: Double(pad.leftThumbstick.yAxis.value),
                rightX: Double(pad.rightThumbstick.xAxis.value), rightY: Double(pad.rightThumbstick.yAxis.value),
                leftTrigger: Double(pad.leftTrigger.value), rightTrigger: Double(pad.rightTrigger.value), pressed: pressed)
            return try snapshot.signal(route)
        case .face: return try nextFaces()[0]
        case nil: return nil
        }
    }

    /// Poll the camera only once per clock tick, even for a multi-face cast.
    func nextFaces() throws -> [FacePerformance.Signal?] {
        guard source == .face, let frame = session?.currentFrame, frame.timestamp > frameTime else {
            return Array(repeating: nil, count: faceCount)
        }
        frameTime = frame.timestamp
        var values = [(id: UUID, x: Double, signal: FacePerformance.Signal?)]()
        let view = simd_inverse(frame.camera.transform)
        for case let face as ARFaceAnchor in frame.anchors where face.isTracked {
            let transform = simd_mul(view, face.transform)
            values.append((face.identifier, Double(transform.columns.3.x), measurement(face, transform)))
        }
        do { return try roster.assign(values, count: faceCount) }
        catch { throw Failure.changed }
    }

    private func measurement(_ face: ARFaceAnchor, _ m: simd_float4x4) -> FacePerformance.Signal? {
        let controls = face.blendShapes
        func blend(_ name: ARFaceAnchor.BlendShapeLocation) -> Double {
            min(1, max(0, controls[name]?.doubleValue ?? 0))
        }
        guard controls[.jawOpen] != nil, controls[.eyeBlinkLeft] != nil,
              controls[.eyeBlinkRight] != nil else { return nil }
        let roll = atan2(Double(m.columns.0.y), Double(m.columns.0.x)) * 180 / Double.pi
        let eyeX = (blend(.eyeLookOutLeft) + blend(.eyeLookInRight)
                    - blend(.eyeLookInLeft) - blend(.eyeLookOutRight)) * 0.5
        let eyeY = (blend(.eyeLookDownLeft) + blend(.eyeLookDownRight)
                    - blend(.eyeLookUpLeft) - blend(.eyeLookUpRight)) * 0.5
        return .init(roll: -roll,
                     horizontal: eyeX, vertical: eyeY,
                     blink: (blend(.eyeBlinkLeft) + blend(.eyeBlinkRight)) * 0.5,
                     jaw: blend(.jawOpen), smile: (blend(.mouthSmileLeft) + blend(.mouthSmileRight)) * 0.5)
    }
}
