import Foundation
import UIKit
import MetricKit

/// Apple delivers actual crash/hang diagnostics asynchronously (not
/// necessarily next launch). No signal handler or crash-time Swift I/O.
final class PhoneCrashReporter: NSObject, MXMetricManagerSubscriber {
    static let shared = PhoneCrashReporter()
    let journal = PhoneCrashJournal(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PhoneDiagnostics", isDirectory: true))
    private var started = false
    private var observers: [NSObjectProtocol] = []

    @MainActor
    func start() {
        guard !started else { return }
        started = true
        do { try journal.recoverPrevious() } catch { DiagLog.error("诊断", "无法恢复上次会话标记") }
        MXMetricManager.shared.add(self)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.markActive()
        })
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.willTerminateNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.markInactive()
                DiagLog.shared.flush()
            })
        }
        if UIApplication.shared.applicationState == .active { markActive() }
    }

    private func markActive() {
        do { try journal.markActive() } catch { DiagLog.error("诊断", "无法保存前台会话标记") }
    }

    private func markInactive() {
        do { try journal.markInactive() } catch { DiagLog.error("诊断", "无法清除前台会话标记") }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads where payload.crashDiagnostics?.isEmpty == false || payload.hangDiagnostics?.isEmpty == false {
            do {
                try journal.recordDiagnostic(payload.jsonRepresentation())
                let crashes = payload.crashDiagnostics ?? []
                let hangs = payload.hangDiagnostics ?? []
                let signal = crashes.first?.signal.map { " · 首个信号 \($0.intValue)" } ?? ""
                DiagLog.note("诊断", "已保存 Apple MetricKit 崩溃/卡顿报告 · 崩溃 \(crashes.count) · 卡顿 \(hangs.count)" + signal)
            } catch {
                DiagLog.error("诊断", "MetricKit 报告未能保存（过大或存储失败）")
            }
        }
    }
}
