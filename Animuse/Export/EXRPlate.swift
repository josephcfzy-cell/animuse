import Foundation

/// The working document stores color-managed PNG assets rather than external
/// URLs. Keep EXR conversion off the UI thread and make the layer undoable.
struct EXRPlate {
    let name: String
    let width: Int
    let height: Int
    let color: SequenceColor
    let clipped: Bool
    let encoded: String

    static func loadBytes(_ url: URL) throws -> Data {
        guard url.isFileURL, url.pathExtension.lowercased() == "exr" else { throw EXRImage.Problem.unavailable }
        #if canImport(Darwin)
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        #endif
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize else {
            throw EXRImage.Problem.unavailable
        }
        guard size > 0, size <= EXRImage.maxBytes else { throw EXRImage.Problem.size }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: size + 1), bytes.count == size else { throw EXRImage.Problem.structure }
        return bytes
    }

    static func load(_ url: URL) throws -> EXRPlate {
        let frame = try EXRImage.decode(loadBytes(url))
        let png = try SequencePNG.encodeStraight(frame.rgba, width: frame.width, height: frame.height, color: .linearSRGB)
        let name = String(url.deletingPathExtension().lastPathComponent.prefix(64))
        return EXRPlate(name: name.isEmpty ? "EXR" : name, width: frame.width, height: frame.height,
                        color: frame.color, clipped: frame.clipped, encoded: png.base64EncodedString())
    }

    func adding(to project: Project) throws -> (project: Project, layer: UUID) {
        var copy = project
        let w = Double(width), h = Double(height)
        let fit = min(1.0, project.canvasWidth / w, project.canvasHeight / h)
        let center = Vec2(project.canvasWidth / 2, project.canvasHeight / 2)
        let order = project.maxOrder.addingReportingOverflow(10)
        guard fit > 0, fit.isFinite, !order.overflow else { throw EXRImage.Problem.layout }
        let asset = Asset(name: name, pngBase64: encoded)
        let layer = Layer(name: name, kind: .image, order: order.partialValue, assetID: asset.id,
                          pivot: center, bounds: Rect(center: center, size: Vec2(w * fit, h * fit)))
        copy.assets.append(asset)
        copy.layers.append(layer)
        try ProjectFile.validate(copy)
        return (copy, layer.id)
    }
}
