import Foundation

/// A stereo readback evaluates the editable geometry, not a translated mono
/// poster. These render-only plates never become clipboard, history or file
/// state; the original mesh, key IDs, layer IDs and stored PNGs remain intact.
struct StereoMeshFrame {
    struct Plate {
        let index: Int
        let side: Int
        /// Straight-alpha sRGB in track-local coordinates, top left first.
        let rgba: [UInt8]
    }

    let pose: Pose
    let plates: [Plate]

    enum Problem: LocalizedError {
        case ownership(String), budget
        var errorDescription: String? {
            switch self {
            case let .ownership(name):
                return "无法为「\(name)」重投影双眼：三维投影片或源时钟已独立修改。请重新取样或在未重定时的三维轨使用。"
            case .budget:
                return "双眼立体网格单次取样超出预算。请减少同时显示的网格、网格分辨率或光圈采样。"
            }
        }
    }

    init(project: Project, time: Double) throws {
        try Task.checkCancellation()
        let pose = Pose(project:project,time:time)
        self.pose = pose
        guard project.camera.multiplane?.stereo != nil else { plates = []; return }
        let roots = project.layers.filter { $0.meshStage?.projectRadius != nil }
        guard !roots.isEmpty else { plates = []; return }
        let indices = Dictionary(project.layers.enumerated().map { ($0.element.id,$0.offset) },
                                 uniquingKeysWith: { first,_ in first })
        let stencils = Set(project.layers.flatMap { $0.maskStencils.map(\.source) })
            .union(GroupCompositeEdit.memberSourceIDs(in:project))
        let assets = Dictionary(project.assets.map { ($0.id,$0.pngBase64) },uniquingKeysWith: { first,_ in first })
        var result = [Plate](), coverage = 160_000_000, area = 24_000_000, faces = 2_000_000
        for root in roots {
            guard let mesh = root.meshStage else { continue }
            let selected = pose.activeChild[root.id]
            for (frame,id) in root.childIDs.enumerated() where id == selected || stencils.contains(id) {
                try Task.checkCancellation()
                let invalid = Problem.ownership(root.name)
                guard let index = indices[id] else { throw invalid }
                let leaf = project.layers[index]
                guard stencils.contains(id) || pose.effectiveOpacity(leaf) > 0 else { continue }
                guard mesh.frameClock == project.frameClock,
                      root.kind == .switchLayer, root.tags.contains(MeshStage.tag),
                      !root.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
                      root.childIDs.count == mesh.frames, mesh.checksums.count == mesh.frames,
                      leaf.kind == .image, leaf.parentID == root.id, leaf.tags == [MeshStage.frameTag],
                      let assetID = leaf.assetID, let base64 = assets[assetID], base64.utf8.count <= 8_000_000,
                      let png = Data(base64Encoded:base64), ZipCRC32.checksum(png) == mesh.checksums[frame] else {
                    throw invalid
                }
                guard let eye = try mesh.stageEye(frame:frame,root:root,pose:pose) else { throw MeshStage.Failure.stageCamera }
                let rays = max(1,eye.pupil.count)
                let faceCount = (mesh.scene?.objects ?? []).reduce(mesh.triangles.count) { $0+$1.triangles.count }
                guard result.count < 16, (16...1024).contains(mesh.side), faceCount <= faces / rays,
                      mesh.side * mesh.side <= area / rays else { throw Problem.budget }
                area -= mesh.side * mesh.side * rays
                faces -= faceCount * rays
                let pixels = try mesh.rgba(frame:frame,side:mesh.side,remaining:&coverage,camera:eye)
                result.append(Plate(index:index,side:mesh.side,rgba:pixels))
            }
        }
        plates = result
    }

    typealias Sample = (Project,Double,Int,Int,StereoMeshFrame?) throws -> [UInt8]

    /// Both the Metal and reference renderer call this inside the temporal
    /// integrator. A 50i field or moving aperture may request its own time.
    static func render(project: Project, time: Double, width: Int, height: Int,
                       sample: Sample) throws -> [UInt8] {
        // Temporal integration below may strip the shutter recipe from
        // individual samples. Reject before it can hide an invalid combo
        // on either eye, including direct preview/reference calls.
        if project.camera.multiplane?.enabled == true, project.camera.exposure?.active == true,
           !CompositeMaskGraph.sources(in:project.layers).isEmpty { throw CompositeMaskGraph.Problem.depth }
        let hasMeshes = project.camera.multiplane?.stereo != nil &&
            project.layers.contains { $0.meshStage?.projectRadius != nil }
        return try FilmExposureRenderer.render(project:project,time:time,width:width,height:height) { p,t,w,h in
            let mesh = hasMeshes ? try StereoMeshFrame(project:p,time:t) : nil
            return try sample(p,t,w,h,mesh)
        }
    }

    /// Install unique temporary asset values for this eye only. Retaining
    /// the old assets is necessary if another image also references a PNG.
    func installing(_ encode: (Plate) throws -> Data) throws -> (Project,Set<UUID>) {
        var snapshot = pose.project, ids = Set<UUID>()
        for plate in plates {
            try Task.checkCancellation()
            let layer = snapshot.layers[plate.index]
            let png = try encode(plate)
            guard !png.isEmpty else { throw MeshStage.Failure.geometry }
            let asset = Asset(name:layer.name,pngBase64:png.base64EncodedString())
            snapshot.assets.append(asset)
            snapshot.layers[plate.index].assetID = asset.id
            ids.insert(layer.id)
        }
        return (snapshot,ids)
    }
}
