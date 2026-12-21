import Foundation

/// Independent serial Metal previews never contend for the editor's live renderer.
/// Only bounded PNG data crosses the actor boundary. The director sheet stages,
/// reviews and previews an original board here; nothing depends on a fixed cast.
actor DirectorPreviewBuilder {
    private let stageCompiler = FilmStageCompiler()

    func stage(_ board:DirectorBoard,brief:String,seconds:Int,sources:[DirectorStage.Source],original:Project, originalSets:[String:DirectorScenery]? = nil, originalProps:[String:DirectorPropDrawing]? = nil, shotRepair:DirectorShotRepair? = nil) async throws -> Project {
        let script = FilmAgentStory.Script(board:board,sources:sources,originalSets:originalSets,
                                           originalProps:originalProps,shotRepair:shotRepair)
        return try await stageCompiler.compile(script,brief:brief,seconds:seconds,source:original,hasBackdrop:false)
    }

    func directorPreview(_ project:Project,times:[Double]) throws -> [Data] {
        guard (1...120).contains(times.count),let renderer = Renderer.make(),renderer.setupError == nil else { throw ExportError.noRenderer }
        return try renderShot(project,with:renderer,times:times,longEdge:480)
    }

    private func renderShot(_ project: Project, with renderer: Renderer, times: [Double], longEdge: Double) throws -> [Data] {
        let scale = longEdge / max(project.canvasWidth, project.canvasHeight)
        let width = max(1, Int((project.canvasWidth * scale).rounded()))
        let height = max(1, Int((project.canvasHeight * scale).rounded()))
        let mattes = try CompositeMaskGraph.plan(project)
        if !mattes.order.isEmpty {
            renderer.prepare(project:project,streamingShotAssets:true)
        } else {
            try prepareReviewAssets(project,with:renderer,times:times)
        }
        return try times.map { t in
            try Task.checkCancellation()
            return try autoreleasepool {
                guard let pixels = renderer.renderBGRA(project: project, time: t, width: width, height: height),
                      let data = Exporter.pngData(from: pixels, width: width, height: height) else {
                    throw ExportError.renderFailed
                }
                return data
            }
        }
    }

    private func prepareReviewAssets(_ project:Project, with renderer:Renderer, times:[Double]) throws {
        // Prepare textures only for the selected samples; pose evaluation still uses the full project.
        var required = Set<UUID>()
        for t in times {
            try Task.checkCancellation()
            let pose = Pose(project: project, time: t)
            for layer in project.layers where pose.isVisible(layer) && !pose.isBlankRenderDrawing(layer) {
                required.insert(layer.id)
                for m in layer.maskStencils where pose.layerAt(m.source)?.isRenderable == true { required.insert(m.source) }
            }
        }
        var assets = project
        assets.layers.removeAll { $0.isRenderable && !required.contains($0.id) }
        renderer.prepare(project: assets)
        guard !required.isEmpty, required.allSatisfy({ renderer.cache.asset(for: $0) != nil }) else {
            throw ExportError.renderFailed
        }
    }
}
