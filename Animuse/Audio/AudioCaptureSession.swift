import AVFoundation
import UIKit

/// AVAudioSession belongs to the process, not a window. Voice commands and recordings
/// must never deactivate an input session acquired by another editor or document.
@MainActor
final class AudioCaptureSession {
    private static var owner: UUID?
    static var isActive: Bool { owner != nil }

    private let token = UUID()
    private let restore: @MainActor () -> Void
    private var observations: [NSObjectProtocol] = []

    init(measurement: Bool, interrupted: @escaping @MainActor () -> Void) throws {
        guard Self.owner == nil else { throw LipSyncError.microphoneBusy }
        guard UIApplication.shared.applicationState != .background else { throw CancellationError() }
        let session = AVAudioSession.sharedInstance()
        let category = session.category, mode = session.mode, options = session.categoryOptions
        restore = { [token] in
            guard Self.owner == token else { return }
            Self.owner = nil
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try? session.setCategory(category, mode: mode, options: options)
        }
        do {
            try session.setCategory(.playAndRecord, mode: measurement ? .measurement : .default,
                                    options: [.defaultToSpeaker])
            try session.setActive(true)
        } catch {
            try? session.setCategory(category, mode: mode, options: options)
            throw error
        }
        Self.owner = token
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification,
                     AVAudioSession.mediaServicesWereResetNotification, UIApplication.didEnterBackgroundNotification] {
            observations.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [token] notification in
                if name == AVAudioSession.interruptionNotification,
                   notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt != AVAudioSession.InterruptionType.began.rawValue { return }
                if name == AVAudioSession.routeChangeNotification,
                   notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt != AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { return }
                Task { @MainActor in
                    guard Self.owner == token else { return }
                    interrupted()
                }
            })
        }
    }

    func close() {
        observations.forEach { NotificationCenter.default.removeObserver($0) }
        observations.removeAll()
        restore()
    }

    deinit {
        observations.forEach { NotificationCenter.default.removeObserver($0) }
        let release = restore
        Task { @MainActor in release() }
    }
}
