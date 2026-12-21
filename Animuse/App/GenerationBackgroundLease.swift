import Foundation
#if os(iOS) && !ANIMUSE_FILM_HOST
import UIKit
#if canImport(BackgroundTasks)
import BackgroundTasks
#endif

/// One finite system execution grant per user-started film. No location,
/// audio, tracking, automatic network retries or background-only jobs.
@MainActor
final class GenerationBackgroundLease {
    private var fallback: UIBackgroundTaskIdentifier = .invalid
    private var finished = false
    private var onExpire: (() -> Void)?
    private var requestedID: String?
    private var continuous: AnyObject?
    private var latestStatus = "读取故事与素材"
    private var latestProgress: Double = 0

    init(onExpire: @escaping () -> Void) {
        self.onExpire = onExpire
    }

    func start() {
        guard !finished, UIApplication.shared.applicationState != .background else { return }
        fallback = UIApplication.shared.beginBackgroundTask(withName: "Animuse generation") { [weak self] in
            Task { @MainActor in
                guard let self, !self.finished else { return }
                self.endFallback()
                // A granted continuous task has its own expiration handler.
                if self.continuous == nil { self.expireIfBackground() }
            }
        }
        #if canImport(BackgroundTasks) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let prefix = Bundle.main.bundleIdentifier ?? "com.minis.animuse"
            let identifier = prefix + ".generation." + UUID().uuidString
            let accepted = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
                guard let task = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                Task { @MainActor in
                    guard let self, !self.finished else {
                        task.setTaskCompleted(success: false)
                        return
                    }
                    self.continuous = task
                    task.expirationHandler = { [weak self] in
                        Task { @MainActor in self?.expire() }
                    }
                    self.report(self.latestStatus, self.latestProgress)
                    self.endFallback()
                    DiagLog.note("后台制作", "系统已授予持续处理任务")
                }
            }
            if accepted {
                let request = BGContinuedProcessingTaskRequest(identifier: identifier,
                    title: "Animuse 动画制作", subtitle: latestStatus)
                request.strategy = .fail
                do {
                    try BGTaskScheduler.shared.submit(request)
                    requestedID = identifier
                    DiagLog.note("后台制作", "已申请系统持续处理")
                } catch {
                    DiagLog.note("后台制作", "持续处理未获准，使用有限后台时间")
                }
            }
        }
        #endif
    }

    func report(_ status: String, _ value: Double) {
        guard !finished else { return }
        latestStatus = status
        latestProgress = value.isFinite ? min(1, max(0, value)) : 0
        #if canImport(BackgroundTasks) && compiler(>=6.2)
        if #available(iOS 26.0, *), let task = continuous as? BGContinuedProcessingTask {
            task.progress.totalUnitCount = 1000
            task.progress.completedUnitCount = Int64(latestProgress * 1000)
            // Do not put story text, actor names or user credentials on the lock screen.
            task.updateTitle("Animuse 动画制作", subtitle: "制作进度 \(Int(latestProgress * 100))%")
        }
        #endif
    }

    private func expireIfBackground() {
        if UIApplication.shared.applicationState == .background { expire() }
    }

    private func expire() {
        guard !finished else { return }
        DiagLog.note("后台制作", "系统结束后台执行时间或用户停止任务")
        onExpire?()
        finish(success: false)
    }

    private func endFallback() {
        guard fallback != .invalid else { return }
        let id = fallback
        fallback = .invalid
        UIApplication.shared.endBackgroundTask(id)
    }

    func finish(success: Bool) {
        guard !finished else { return }
        finished = true
        onExpire = nil
        #if canImport(BackgroundTasks) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let task = continuous as? BGContinuedProcessingTask {
                if success { task.progress.completedUnitCount = task.progress.totalUnitCount }
                task.setTaskCompleted(success: success)
            } else if let requestedID {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: requestedID)
            }
        }
        #endif
        continuous = nil
        requestedID = nil
        endFallback()
    }

    /// Unsigned/sideloaded builds cannot assume the background GPU entitlement.
    /// Preserve the in-memory job and wait before submitting another Metal frame.
    static var isBackground: Bool { UIApplication.shared.applicationState == .background }

    static func waitForForegroundGPU() async throws {
        while UIApplication.shared.applicationState == .background {
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        try Task.checkCancellation()
    }
}

#else
@MainActor
final class GenerationBackgroundLease {
    init(onExpire: @escaping () -> Void) {}
    func start() {}
    func report(_ status: String, _ value: Double) {}
    func finish(success: Bool) {}
    static var isBackground: Bool { false }
    static func waitForForegroundGPU() async throws { try Task.checkCancellation() }
}
#endif
