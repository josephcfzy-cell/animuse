import Foundation

/// Same queue lock, cancellation epoch and result slot as video / EXR.
extension AppModel {
    @discardableResult
    func startFrameDelivery(_ recipe: FrameDeliveryRecipe, layerCompID: UUID? = nil) throws -> UUID {
        guard !renderQueue.isRunning, exportTask == nil, !isRecording, !filmInstallationInProgress else {
            throw ExportError.setupFailed("已有导出、录音或装片任务，请完成后再试。")
        }
        guard !recipe.split || layerCompID == nil else { throw FrameDeliveryProblem.format }
        let snapshot = try project.layerCompSnapshot(id: layerCompID)
        let time = currentTime
        let plan = try recipe.plan(project: snapshot, playhead: time)
        let epoch = UUID()
        let stem = "Animuse-\(recipe.format.label)-\(plan.range.lowerBound)-\(epoch.uuidString.prefix(10))"
        let url = ProjectStore.exportsDirectory.appendingPathComponent(stem + "." + plan.fileExtension)
        exportEpoch = epoch
        exportResult = nil
        exportMessage = nil
        exportProgress = 0
        let progress: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor [weak self] in
                guard let self, self.exportEpoch == epoch, self.exportTask != nil else { return }
                self.exportProgress = max(value, self.exportProgress ?? 0)
            }
        }
        let done: @MainActor @Sendable (Result<Int, Error>) -> Void = { [weak self] result in
            guard let self, self.exportEpoch == epoch else {
                // A late successful write from a cancelled / closed document
                // is never advertised as a result for the next document.
                if case .success = result { try? FileManager.default.removeItem(at: url) }
                return
            }
            self.exportProgress = nil
            self.exportTask = nil
            switch result {
            case .success(let n):
                self.exportResult = url
                self.exportMessage = "已导出 \(n) 张 \(recipe.format.label) · \(url.lastPathComponent)"
            case .failure(let problem):
                if problem is CancellationError { return }
                self.exportMessage = problem.localizedDescription
                self.showToast(problem.localizedDescription, error: true)
            }
        }
        exportTask = Task.detached(priority: .userInitiated) {
            do {
                try Task.checkCancellation()
                let renderer: Renderer? = recipe.format == .svg ? nil : Renderer.make()
                var lastPercent = -1
                let count = try recipe.write(project: snapshot, playhead: time, to: url, prepare: { pass in
                    guard let renderer else { throw ExportError.noRenderer }
                    renderer.prepare(project: pass, streamingShotAssets: true)
                }, render: { pass, t, width, height in
                    try autoreleasepool {
                        guard let pixels = renderer?.renderBGRA(project: pass, time: t, width: width, height: height) else {
                            throw ExportError.renderFailed
                        }
                        return pixels
                    }
                }, progress: { fraction in
                    let percent = Int(fraction * 100)
                    if percent > lastPercent { lastPercent = percent; progress(fraction) }
                })
                await done(.success(count))
            } catch { await done(.failure(error)) }
        }
        return epoch
    }
}
