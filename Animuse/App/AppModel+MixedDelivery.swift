import Foundation

extension AppModel {
    /// Only called by the review sheet's explicit device-render button.
    /// Merely receiving a plan or dismissing a sheet cannot start an export.
    @discardableResult
    func startMixedDelivery(_ proposed:MovieBatchPlan) throws -> UUID {
        guard let pending = pendingStudioHandoff,
              pending.matches(epoch:documentEpoch,revision:revision),
              case .renderPlan(let plan) = pending.kind,
              plan.range == proposed.range, plan.clock == proposed.clock, plan.audio == proposed.audio,
              plan.width == proposed.width, plan.height == proposed.height,
              plan.chunk == proposed.chunk, plan.companion == proposed.companion else {
            throw ExportError.setupFailed("预检已经过期，请重新生成清单。")
        }
        guard !renderQueue.isRunning, exportTask == nil, !isRecording, !inputActive,
              !filmInstallationInProgress, speechTask == nil, !baking else {
            throw ExportError.setupFailed("请先完成当前导出、录制或配音。")
        }
        let snapshot = project
        _ = try MixedDelivery.master(snapshot,plan:plan)
        if plan.audio {
            guard let track = snapshot.audio, ProjectStore.audioURL(fileName:track.fileName) != nil else {
                throw ExportError.noAudioFile
            }
        }
        let epoch = UUID()
        let directory = ProjectStore.exportsDirectory
        let url = directory.appendingPathComponent("Animuse-Delivery-" + epoch.uuidString + ".zip")
        exportEpoch = epoch
        exportResult = nil; exportMessage = nil; exportProgress = 0
        let progress:MixedDelivery.Progress = { [weak self] value in
            Task { @MainActor [weak self] in
                guard let self, self.exportEpoch == epoch, self.exportTask != nil, value.isFinite else { return }
                self.exportProgress = max(self.exportProgress ?? 0,min(1,value))
            }
        }
        let done:@MainActor @Sendable (Result<Void,Error>) -> Void = { [weak self] result in
            guard let self, self.exportEpoch == epoch else {
                if case .success = result { try? FileManager.default.removeItem(at:url) }
                return
            }
            self.exportProgress = nil; self.exportTask = nil
            switch result {
            case .success:
                self.exportResult = url
                let sequence = plan.companion.isEmpty ? "" : "、\(plan.range.count) 张 \(plan.companion.uppercased())"
                self.exportMessage = "已生成 \(plan.segments) 段 MP4\(sequence)、首尾样帧和清单。"
                self.showToast("混合交付已完成，可在导出面板中保存 ZIP。")
            case .failure(let error):
                if error is CancellationError { return }
                self.exportMessage = error.localizedDescription
                self.showToast(error.localizedDescription,error:true)
            }
        }
        exportTask = Task.detached(priority:.userInitiated) {
            do {
                try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                try await NativeMixedDelivery.write(project:snapshot,plan:plan,to:url,progress:progress)
                await done(.success(()))
            } catch { await done(.failure(error)) }
        }
        finishStudioHandoff(pending,confirm:false)
        return epoch
    }
}

enum NativeMixedDelivery {
    static func write(project:Project,plan:MovieBatchPlan,to url:URL,
                      progress:@escaping MixedDelivery.Progress) async throws {
        try await MixedDelivery.write(project:project,plan:plan,to:url,movie:{ draft,audio,folder,relay in
            let clip = try await NativeFilmMaster.render(project:draft,settings:.init(includeAudio:audio),
                                                         directory:folder,progress:relay)
            guard let cuts = draft.filmMaster?.cuts, cuts.count == 1,
                  clip.spec.frames == cuts[0].count, clip.spec.hasAudio == audio,
                  clip.spec.fps == plan.clock.nominal, clip.spec.denominator == plan.clock.denominator else {
                throw BatchRenderProblem.badMedia
            }
            return clip.url
        },still:{ p,recipe,destination,relay in
            guard let renderer = Renderer.make() else { throw ExportError.noRenderer }
            try recipe.write(project:p,playhead:0,to:destination,prepare:{ scene in
                renderer.prepare(project:scene,streamingShotAssets:true)
            },render:{ scene,time,width,height in
                try autoreleasepool {
                    guard let bytes = renderer.renderBGRA(project:scene,time:time,width:width,height:height) else {
                        throw ExportError.renderFailed
                    }
                    return bytes
                }
            },progress:relay)
        },progress:progress)
    }
}
