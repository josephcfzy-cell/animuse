import Foundation

extension BatchRenderQueue {
    static let recoveries = BatchRecoveryShelf(root:
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BatchRecovery", isDirectory: true))

    static func native() -> BatchRenderQueue {
        recoveries.makeQueue(directory: ProjectStore.exportsDirectory, worker: NativeBatchRenderer())
    }
}

/// Runs off the main actor, one saved document at a time. Never opens an
/// editor, starts playback or rewrites a project in the document library.
struct NativeBatchRenderer: BatchGridChecking {
    func plannedSpec(id: String, settings: BatchRenderSettings) async throws -> BatchMovieSpec {
        try Task.checkCancellation()
        return try BatchProjectInput(library: ProjectStore.library, id:id,
                                     audioDirectory:ProjectStore.audioDirectory, settings:settings).spec
    }

    func render(_ request: BatchRenderRequest, to url: URL,
                progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec {
        try await render(request, to:url, cache:nil, progress:progress)
    }

    func render(_ request: BatchRenderRequest, to url: URL, cache: BatchSliceCache?,
                progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec {
        switch request {
        case .document(let id, let settings):
            try Task.checkCancellation()
            let input = try BatchProjectInput(library: ProjectStore.library, id: id,
                                              audioDirectory: ProjectStore.audioDirectory, settings: settings)
            let project = input.project, spec = input.spec
            var options = ExportOptions()
            options.format = .mp4
            options.fps = project.fps
            options.scale = settings.halfSize ? 0.5 : 1.0
            options.includeAudio = settings.includeAudio
            options.highQualityMP4 = true
            options.completeLastFrame = true
            let (w, h) = try Exporter.dimensions(project: project, options: options)
            guard (w, h) == (spec.width, spec.height),
                  options.frameCount(in:project) == spec.frames else {
                throw BatchRenderProblem.invalidSource
            }
            try Task.checkCancellation()
            let seconds = settings.segmentSeconds ?? project.renderCheckpointSeconds
            let spans = try BatchSliceCache.spans(spec:spec,seconds:seconds)
            if let cache, let seconds, !spans.isEmpty {
                guard let fingerprint = input.documentDigest else { throw BatchRenderProblem.checkpoint }
                let scratch = url.deletingLastPathComponent()
                options.includeAudio = false
                let videoOptions = options
                let chunks = try await cache.collect(spec:spec,seconds:seconds,source:fingerprint,
                    engine:"scene-v8-metal-mp4-hq",scratch:scratch,progress:progress) { span, subspec, destination in
                        let movie = try await Exporter().export(project:project,options:videoOptions,
                                                               workingDirectory:scratch,videoSpan:span) { percent in
                            progress(0.8 * (Double(span.lowerBound) + Double(span.count) * percent) / Double(spec.frames))
                        }
                        guard movie.frameCount == subspec.frames else { throw BatchRenderProblem.badMedia }
                        try await NativeBatchReel.verify(BatchMovie(url:movie.url,spec:subspec))
                        try Task.checkCancellation()
                        try FileManager.default.moveItem(at:movie.url,to:destination)
                    }
                let video = input.audioURL == nil ? url : scratch.appendingPathComponent("spans.mp4")
                try await NativeBatchReel.assembleSlices(chunks,to:video) { progress(0.8 + 0.1 * $0) }
                try Task.checkCancellation()
                if let source = input.audioURL {
                    try await Exporter.mux(video:video,audio:source,duration:spec.seconds(spec.frames),to:url)
                }
                progress(0.95)
                try await NativeBatchReel.verify(BatchMovie(url:url,spec:spec))
                return spec
            }
            let output = try await Exporter().export(project: project, options: options,
                                                     workingDirectory: url.deletingLastPathComponent()) {
                progress(0.91 * $0)
            }
            guard output.frameCount == spec.frames else { throw BatchRenderProblem.badMedia }
            try Task.checkCancellation()
            progress(0.94)
            try await NativeBatchReel.verify(BatchMovie(url: output.url, spec: spec))
            try Task.checkCancellation()
            try FileManager.default.moveItem(at: output.url, to: url)
            return spec
        case .reel(let plan):
            try await NativeBatchReel.assemble(plan, to: url, progress: progress)
            return plan.result
        }
    }
}
