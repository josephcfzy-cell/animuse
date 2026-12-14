import Foundation

/// A single result can arrive from the Speech callback, cancellation or the timeout.
/// Never call back into AVFoundation (or resume a continuation) while holding the lock.
final class VoiceOperation<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?
    private var timer: DispatchWorkItem?
    private var stopWork: (() -> Void)?
    private var finished = false
    private var shouldStop = false

    func run(timeout: TimeInterval, timeoutError: Error,
             start: (@escaping (Result<Value, Error>) -> Void) -> (() -> Void)) async throws -> Value {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let timer = DispatchWorkItem { [weak self] in self?.resolve(.failure(timeoutError)) }
                lock.lock()
                guard !finished else {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.timer = timer
                self.continuation = continuation
                lock.unlock()

                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timer)
                let stop = start { [weak self] result in self?.resolve(result) }
                // A synchronous callback or a cancellation can win before start returns.
                lock.lock()
                let stopImmediately = finished && shouldStop
                if !finished { stopWork = stop }
                lock.unlock()
                if stopImmediately { stop() }
            }
        } onCancel: {
            self.resolve(.failure(CancellationError()))
        }
    }

    private func resolve(_ result: Result<Value, Error>) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        if case .failure = result { shouldStop = true }
        let continuation = self.continuation
        let timer = self.timer
        let stop = self.stopWork
        self.continuation = nil
        self.timer = nil
        self.stopWork = nil
        lock.unlock()

        timer?.cancel()
        if case .failure = result { stop?() }
        continuation?.resume(with: result)
    }
}
