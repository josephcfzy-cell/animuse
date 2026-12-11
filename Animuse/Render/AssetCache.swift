import Foundation
import UIKit
import MetalKit
import simd

struct Vertex {
    var position: SIMD2<Float>
    var uv: SIMD2<Float>
    var color: SIMD4<Float>
    var boneIndex: SIMD4<Float>
    var boneWeight: SIMD4<Float>
}

/// Mirrors LayerUniforms in Shaders.metal (float4x4, float4, float4, float4x4 → 112 bytes, std140-compatible layout).
struct LayerUniforms {
    var layerMatrix: simd_float4x4
    var tint: SIMD4<Float>
    var maskRect: SIMD4<Float>
    var maskMatrix: simd_float4x4
}

extension Rect {
    var cgRect: CGRect { CGRect(x: minX, y: minY, width: width, height: height) }
}

extension VectorShape {
    var cgBounds: CGRect { VectorArt.computeBounds([self]).cgRect }
}

extension AffineTransform {
    /// 2D affine -> 4x4 (z passes through unchanged).
    var simd4: simd_float4x4 {
        simd_float4x4(columns: (
            SIMD4<Float>(Float(a), Float(b), 0, 0),
            SIMD4<Float>(Float(c), Float(d), 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(Float(tx), Float(ty), 0, 1)
        ))
    }
}

enum VectorRasterizer {
    static func cgPath(for shape: VectorShape) -> CGPath {
        let path = CGMutablePath()
        var started = false
        func pt(_ v: Vec2) -> CGPoint { CGPoint(x: v.x, y: v.y) }
        for c in shape.commands {
            switch c {
            case .move(let p):
                path.move(to: pt(p)); started = true
            case .line(let p):
                if started { path.addLine(to: pt(p)) } else { path.move(to: pt(p)); started = true }
            case .quad(let c1, let p):
                if !started { path.move(to: pt(p)); started = true }
                path.addQuadCurve(to: pt(p), control: pt(c1))
            case .cubic(let c1, let c2, let p):
                if !started { path.move(to: pt(p)); started = true }
                path.addCurve(to: pt(p), control1: pt(c1), control2: pt(c2))
            case .close:
                path.closeSubpath()
                started = false
            }
        }
        return path
    }

    static func draw(_ shape: VectorShape, in cg: CGContext, outline: (UIColor, Double)? = nil) {
        guard !shape.commands.isEmpty else { return }
        let path = cgPath(for: shape)
        cg.saveGState()
        cg.setAlpha(CGFloat(max(0, min(1, shape.opacity))))
        if let (color, width) = outline {
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(CGFloat(width * 2))
            cg.setLineJoin(.round)
            cg.addPath(path)
            cg.strokePath()
        }
        let fill = HexColor.parse(shape.fillHex)
        if let grad = shape.gradient, fill.a > 0.001, let stops = grad.stops, stops.count >= 2 {
            // Multi-stop / radial gradients (SVG imports). Coordinates are in the shape's bounding-box units.
            let b = shape.cgBounds
            let cs = CGColorSpaceCreateDeviceRGB()
            let locations: [CGFloat] = stops.map { CGFloat(max(0, min(1, $0.offset))) }
            if let cgGrad = CGGradient(colorsSpace: cs, colors: stops.map { uiColor($0.hex).cgColor } as CFArray, locations: locations) {
                cg.addPath(path)
                cg.clip()
                if grad.isRadial {
                    let c = grad.start ?? Vec2(0.5, 0.5)
                    cg.saveGState()
                    cg.translateBy(x: CGFloat(b.minX), y: CGFloat(b.minY))
                    cg.scaleBy(x: CGFloat(max(1, b.width)), y: CGFloat(max(1, b.height)))
                    cg.drawRadialGradient(cgGrad, startCenter: CGPoint(x: c.x, y: c.y), startRadius: 0,
                                          endCenter: CGPoint(x: c.x, y: c.y), endRadius: CGFloat(max(0.001, grad.radius ?? 0.5)),
                                          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    cg.restoreGState()
                } else {
                    let s = grad.start ?? Vec2(0, 0.5), e = grad.end ?? Vec2(1, 0.5)
                    cg.drawLinearGradient(cgGrad,
                                          start: CGPoint(x: b.minX + s.x * b.width, y: b.minY + s.y * b.height),
                                          end: CGPoint(x: b.minX + e.x * b.width, y: b.minY + e.y * b.height),
                                          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                cg.restoreGState()
                if let s = shape.strokeHex, shape.strokeWidth > 0 {
                    let sc = HexColor.parse(s)
                    cg.saveGState()
                    cg.setStrokeColor(red: CGFloat(sc.r), green: CGFloat(sc.g), blue: CGFloat(sc.b), alpha: CGFloat(sc.a))
                    cg.setLineWidth(CGFloat(shape.strokeWidth))
                    cg.setLineJoin(.round)
                    cg.setLineCap(.round)
                    cg.addPath(path)
                    cg.strokePath()
                    cg.restoreGState()
                }
                return
            }
        } else if let grad = shape.gradient, fill.a > 0.001 {
            let from = HexColor.parse(grad.fromHex), to = HexColor.parse(grad.toHex)
            let cs = CGColorSpaceCreateDeviceRGB()
            if let cgGrad = CGGradient(colorsSpace: cs, colors: [UIColor(red: from.r, green: from.g, blue: from.b, alpha: 1).cgColor, UIColor(red: to.r, green: to.g, blue: to.b, alpha: 1).cgColor] as CFArray, locations: [0, 1]) {
                let b = shape.cgBounds
                let ang = grad.angleDeg * Angle.deg2rad
                let c = CGPoint(x: b.midX, y: b.midY)
                let L = hypot(b.width, b.height) / 2
                cg.addPath(path)
                cg.clip()
                cg.drawLinearGradient(cgGrad, start: CGPoint(x: c.x - cos(ang) * L, y: c.y - sin(ang) * L), end: CGPoint(x: c.x + cos(ang) * L, y: c.y + sin(ang) * L), options: [])
            }
        } else if fill.a > 0.001 {
            cg.setFillColor(red: CGFloat(fill.r), green: CGFloat(fill.g), blue: CGFloat(fill.b), alpha: CGFloat(fill.a))
            cg.addPath(path)
            cg.fillPath(using: .winding)
        }
        if let s = shape.strokeHex, shape.strokeWidth > 0 {
            let sc = HexColor.parse(s)
            cg.setStrokeColor(red: CGFloat(sc.r), green: CGFloat(sc.g), blue: CGFloat(sc.b), alpha: CGFloat(sc.a))
            cg.setLineWidth(CGFloat(shape.strokeWidth))
            cg.setLineJoin(.round)
            cg.setLineCap(.round)
            cg.addPath(path)
            cg.strokePath()
        }
        cg.restoreGState()
    }

    static func uiColor(_ hex: String) -> UIColor {
        let c = HexColor.parse(hex)
        return UIColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)
    }

    struct Raster {
        var image: CGImage
        /// Transparent padding (design units) added around the art so glows/shadows are not clipped.
        var pad: Double
        /// Art size in design units (without padding).
        var size: Vec2
    }

    /// Rasterizes vector art (bounds-relative) at `scale` pixels per design unit, capped to 2048 px,
    /// applying Moho-style shape effects (shadow, glow, outline, blur).
    static func rasterize(_ art: VectorArt, effects: LayerEffects = LayerEffects(), scale: CGFloat = 2) -> Raster? {
        guard !art.isEmpty, art.bounds.width > 0.5, art.bounds.height > 0.5 else { return nil }
        let w = art.bounds.width, h = art.bounds.height
        let pad = effects.isActive ? (effects.outlineWidth + effects.glowRadius + effects.shadowBlur + max(abs(effects.shadowOffset.x), abs(effects.shadowOffset.y)) + effects.blur * 2 + 4) : 0
        let total = Vec2(w + pad * 2, h + pad * 2)
        let s = min(scale, CGFloat(2048.0 / max(total.x, total.y)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(0.5, s)
        format.opaque = false
        format.prefersExtendedRange = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: total.x, height: total.y), format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: -art.bounds.minX + pad, y: -art.bounds.minY + pad)
            cg.setShouldAntialias(true)
            cg.interpolationQuality = .high
            if effects.shadow {
                cg.setShadow(offset: CGSize(width: effects.shadowOffset.x, height: effects.shadowOffset.y), blur: CGFloat(effects.shadowBlur), color: uiColor(effects.shadowColorHex).cgColor)
            }
            if effects.glow {
                cg.setShadow(offset: .zero, blur: CGFloat(effects.glowRadius), color: uiColor(effects.glowColorHex).cgColor)
                for _ in 0..<2 { for shape in art.shapes { draw(shape, in: cg, outline: nil) } }
                cg.setShadow(offset: .zero, blur: 0, color: nil)
            }
            // Re-apply the drop shadow for the final pass so shadow + glow can coexist.
            if effects.shadow {
                cg.setShadow(offset: CGSize(width: effects.shadowOffset.x, height: effects.shadowOffset.y), blur: CGFloat(effects.shadowBlur), color: uiColor(effects.shadowColorHex).cgColor)
            }
            let outline: (UIColor, Double)? = effects.outline ? (uiColor(effects.outlineColorHex), effects.outlineWidth) : nil
            for shape in art.shapes { draw(shape, in: cg, outline: outline) }
            cg.setShadow(offset: .zero, blur: 0, color: nil)
        }
        guard let cg0 = image.cgImage else { return nil }
        var cg = cg0
        if effects.blur > 0, let blurred = Self.blur(cg, radius: effects.blur * s) { cg = blurred }
        return Raster(image: cg, pad: pad, size: Vec2(w, h))
    }

    /// Draws an imported image (with optional effects) into a padded bitmap.
    static func rasterize(image: CGImage, effects: LayerEffects = LayerEffects(), maxSide: Double) -> Raster? {
        let w = Double(image.width), h = Double(image.height)
        guard w > 0, h > 0 else { return nil }
        let fit = min(1.0, maxSide / max(w, h))
        let size = Vec2(w * fit, h * fit)
        let pad = effects.isActive ? (effects.glowRadius + effects.shadowBlur + max(abs(effects.shadowOffset.x), abs(effects.shadowOffset.y)) + effects.blur * 2 + 4) : 0
        let total = Vec2(size.x + pad * 2, size.y + pad * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: total.x, height: total.y), format: format).image { ctx in
            let cg = ctx.cgContext
            if effects.shadow { cg.setShadow(offset: CGSize(width: effects.shadowOffset.x, height: effects.shadowOffset.y), blur: CGFloat(effects.shadowBlur), color: uiColor(effects.shadowColorHex).cgColor) }
            if effects.glow {
                cg.setShadow(offset: .zero, blur: CGFloat(effects.glowRadius), color: uiColor(effects.glowColorHex).cgColor)
                cg.draw(image, in: CGRect(x: pad, y: pad, width: size.x, height: size.y))
            }
            cg.setShadow(offset: .zero, blur: 0, color: nil)
            cg.draw(image, in: CGRect(x: pad, y: pad, width: size.x, height: size.y))
            if effects.outline {
                cg.setLineJoin(.round)
                cg.setStrokeColor(uiColor(effects.outlineColorHex).cgColor)
                cg.setLineWidth(CGFloat(effects.outlineWidth * 2))
                cg.stroke(CGRect(x: pad, y: pad, width: size.x, height: size.y).insetBy(dx: -effects.outlineWidth, dy: -effects.outlineWidth))
            }
        }
        guard let cg0 = img.cgImage else { return nil }
        var cg = cg0
        if effects.blur > 0, let blurred = Self.blur(cg, radius: effects.blur) { cg = blurred }
        return Raster(image: cg, pad: pad, size: size)
    }

    /// Renders a text layer. The layer bounds are a rough estimate; the real glyph size is measured here
    /// and returned so the mesh can be built to match.
    static func rasterizeText(_ spec: TextSpec, bounds: Rect, effects: LayerEffects = LayerEffects()) -> Raster? {
        let font = UIFont.systemFont(ofSize: CGFloat(spec.fontSize), weight: spec.bold ? .bold : .regular)
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: uiColor(spec.colorHex)]
        let para = NSMutableParagraphStyle()
        para.alignment = spec.alignment == "leading" ? .left : spec.alignment == "trailing" ? .right : .center
        if spec.tracking > 0 { para.lineBreakMode = .byWordWrapping }
        attrs[.paragraphStyle] = para
        if spec.tracking != 0 { attrs[.kern] = spec.fontSize * spec.tracking }
        if let s = spec.strokeHex {
            attrs[.strokeColor] = uiColor(s)
            attrs[.strokeWidth] = -max(0.5, spec.fontSize * spec.strokeWidth)
        }
        let str = NSAttributedString(string: spec.text, attributes: attrs)
        let measured = str.boundingRect(with: CGSize(width: spec.boxWidth > 0 ? spec.boxWidth : 10000, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let msize = measured.size
        let size = Vec2(max(msize.width, 4) + spec.fontSize * 0.2, max(msize.height, 4) + spec.fontSize * 0.2)
        let pad = effects.isActive ? (effects.glowRadius + effects.shadowBlur + max(abs(effects.shadowOffset.x), abs(effects.shadowOffset.y)) + effects.blur * 2 + 4) : 0
        let total = Vec2(size.x + pad * 2, size.y + pad * 2)
        let scale = min(2.0, 2048.0 / max(total.x, total.y))
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(0.5, scale)
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: total.x, height: total.y), format: format).image { ctx in
            let cg = ctx.cgContext
            if effects.shadow { cg.setShadow(offset: CGSize(width: effects.shadowOffset.x, height: effects.shadowOffset.y), blur: CGFloat(effects.shadowBlur), color: uiColor(effects.shadowColorHex).cgColor) }
            if effects.glow {
                cg.setShadow(offset: .zero, blur: CGFloat(effects.glowRadius), color: uiColor(effects.glowColorHex).cgColor)
                str.draw(in: CGRect(x: pad, y: pad, width: size.x, height: size.y))
            }
            cg.setShadow(offset: .zero, blur: 0, color: nil)
            str.draw(with: CGRect(x: pad, y: pad, width: size.x, height: size.y), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        guard let cg = img.cgImage else { return nil }
        return Raster(image: cg, pad: pad, size: size)
    }

    static func blur(_ image: CGImage, radius: Double) -> CGImage? {
        guard radius > 0.3, let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        let ctx = CIContext(options: nil)
        guard let out = filter.outputImage, let cg = ctx.createCGImage(out, from: out.extent) else { return nil }
        return cg
    }

    /// Background gradient bitmap (small; sampled linearly).
    static func gradientImage(_ g: Gradient, width: Int = 64, height: Int = 64) -> CGImage? {
        let a = HexColor.parse(g.fromHex), b = HexColor.parse(g.toHex)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let grad = CGGradient(colorsSpace: cs, colors: [UIColor(red: a.r, green: a.g, blue: a.b, alpha: 1).cgColor, UIColor(red: b.r, green: b.g, blue: b.b, alpha: 1).cgColor] as CFArray, locations: [0, 1]) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            let cg = ctx.cgContext
            let r = CGRect(x: 0, y: 0, width: width, height: height)
            let ang = g.angleDeg * Angle.deg2rad
            let c = CGPoint(x: r.midX, y: r.midY)
            let L = hypot(r.width, r.height) / 2
            let dx = cos(ang) * L, dy = sin(ang) * L
            cg.drawLinearGradient(grad, start: CGPoint(x: c.x - dx, y: c.y - dy), end: CGPoint(x: c.x + dx, y: c.y + dy), options: [])
        }.cgImage
    }

    /// Draws into a caller-owned RGBA buffer through a scoped pointer (CGContext keeps the pointer for its lifetime).
    static func withRGBAContext(width: Int, height: Int, opaque: Bool = false, _ body: (CGContext) -> Void) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: max(1, width) * max(1, height) * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info: UInt32 = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
        buf.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress, let ctx = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: cs, bitmapInfo: info) else { return }
            body(ctx)
        }
        return buf
    }

    static func image(fromBase64 b64: String) -> CGImage? {
        guard let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return nil }
        return UIImage(data: data)?.cgImage
    }
}

// MARK: - GPU assets

final class RenderAsset {
    let vertexBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    let indexCount: Int
    let texture: MTLTexture
    let boneIDs: [UUID]
    let hash: Int
    let pixelSize: CGSize

    init(vertexBuffer: MTLBuffer, indexBuffer: MTLBuffer, indexCount: Int, texture: MTLTexture, boneIDs: [UUID], hash: Int, pixelSize: CGSize) {
        self.vertexBuffer = vertexBuffer; self.indexBuffer = indexBuffer; self.indexCount = indexCount
        self.texture = texture; self.boneIDs = boneIDs; self.hash = hash; self.pixelSize = pixelSize
    }
}

enum AssetBuildError: Error { case noDevice, noImage, textureFailed(Error), missingAsset }

final class AssetCache {
    private var assets: [UUID: RenderAsset] = [:]
    private let lock = NSLock()
    private var pending: Set<UUID> = []
    private let queue = DispatchQueue(label: "animuse.assets", qos: .userInitiated)
    private(set) var lastRevision: Int = -1
    private(set) var buildCount = 0

    /// `synchronous` builds everything on the calling thread (export needs every asset before the first frame).
    func update(project: Project, revision: Int, device: MTLDevice, loader: MTKTextureLoader, synchronous: Bool = false) {
        if revision == lastRevision { return }
        lastRevision = revision
        let rest = Pose(project: project, time: 0).boneRest
        let lengths = Dictionary(uniqueKeysWithValues: project.bones.map { ($0.id, $0.length) })
        let valid = Set(project.layers.map { $0.id })
        lock.lock()
        assets = assets.filter { valid.contains($0.key) }
        lock.unlock()
        for layer in project.layers where layer.isRenderable {
            if let e = asset(for: layer.id), e.hash == layer.contentHash { continue }
            if pending.contains(layer.id) { continue }
            // Vector layers build synchronously (cheap); images / text rasterise in the background.
            if (layer.kind == .image || layer.kind == .text) && !synchronous {
                enqueue(layer, project: project, rest: rest, lengths: lengths, device: device, loader: loader)
            } else if let a = try? build(layer: layer, project: project, rest: rest, lengths: lengths, device: device, loader: loader) {
                lock.lock(); assets[layer.id] = a; buildCount += 1; lock.unlock()
            }
        }
    }

    /// Builds every missing or stale asset in the background; the next frame picks the results up.
    func prewarm(project: Project, revision: Int, device: MTLDevice, loader: MTKTextureLoader) {
        let rest = Pose(project: project, time: 0).boneRest
        let lengths = Dictionary(uniqueKeysWithValues: project.bones.map { ($0.id, $0.length) })
        // Only expensive layers (images, text) go to the background; vector layers are cheap and stay synchronous,
        // so the stage is never shown half-built on a slow device.
        for layer in project.layers where layer.isRenderable && (layer.kind == .image || layer.kind == .text) {
            if let e = asset(for: layer.id), e.hash == layer.contentHash { continue }
            if pending.contains(layer.id) { continue }
            enqueue(layer, project: project, rest: rest, lengths: lengths, device: device, loader: loader)
        }
    }

    private func enqueue(_ layer: Layer, project: Project, rest: [UUID: AffineTransform], lengths: [UUID: Double], device: MTLDevice, loader: MTKTextureLoader) {
        pending.insert(layer.id)
        let copy = layer
        queue.async { [weak self] in
            guard let self else { return }
            let a = try? self.build(layer: copy, project: project, rest: rest, lengths: lengths, device: device, loader: loader)
            self.lock.lock()
            self.assets[copy.id] = a
            if a != nil { self.buildCount += 1 }
            self.pending.remove(copy.id)
            self.lock.unlock()
        }
    }

    func isPending(_ id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return pending.contains(id)
    }

    var cachedCount: Int {
        lock.lock(); defer { lock.unlock() }
        return assets.count
    }

    func asset(for id: UUID) -> RenderAsset? {
        lock.lock(); defer { lock.unlock() }
        return assets[id]
    }

    func invalidate() { lastRevision = -1 }

    private func build(layer: Layer, project: Project, rest: [UUID: AffineTransform], lengths: [UUID: Double], device: MTLDevice, loader: MTKTextureLoader) throws -> RenderAsset {
        let effects = layer.effectSettings
        var raster: VectorRasterizer.Raster?
        switch layer.kind {
        case .vector, .particle:
            guard let art = layer.art else { throw AssetBuildError.noImage }
            raster = VectorRasterizer.rasterize(art, effects: effects)
        case .image:
            guard let aid = layer.assetID, let asset = project.assets.first(where: { $0.id == aid }) else { throw AssetBuildError.missingAsset }
            guard let base = VectorRasterizer.image(fromBase64: asset.pngBase64) else { throw AssetBuildError.noImage }
            raster = VectorRasterizer.rasterize(image: base, effects: effects, maxSide: min(2048, max(layer.bounds.width, layer.bounds.height) * 2))
        case .text:
            guard let spec = layer.text else { throw AssetBuildError.noImage }
            raster = VectorRasterizer.rasterizeText(spec, bounds: layer.bounds, effects: effects)
        default:
            throw AssetBuildError.noImage
        }
        guard let r = raster else { throw AssetBuildError.noImage }
        let image = r.image
        let pixel = CGSize(width: image.width, height: image.height)
        // Mesh covers the padded raster so glow / shadows stay inside the textured quad.
        let meshBounds = Rect(center: layer.bounds.center, size: Vec2(r.size.x + r.pad * 2, r.size.y + r.pad * 2))
        let texture: MTLTexture
        do {
            texture = try loader.newTexture(cgImage: image, options: [.SRGB: false])
        } catch {
            throw AssetBuildError.textureFailed(error)
        }
        // A layer may be bound to many bones (cloth grids bind 9+); the palette holds up to 60 matrices
        // (setVertexBytes limit is 4 KB) and each vertex still blends the 4 nearest.
        let bones = Array(layer.boundBoneIDs.prefix(60))
        let cell: Double = layer.kind == .image || layer.kind == .text ? 56 : 20
        let mesh = bones.isEmpty
            ? MeshBuilder.build(bounds: meshBounds, columns: 1, rows: 1, bones: [], mode: .rigid, rest: [:], lengths: [:])
            : MeshBuilder.build(bounds: meshBounds, columns: 1, rows: 1, bones: bones, mode: layer.bindingMode, rest: rest, lengths: lengths, targetCell: cell)
        var verts: [Vertex] = mesh.vertices.map {
            Vertex(position: SIMD2<Float>(Float($0.position.x), Float($0.position.y)),
                   uv: SIMD2<Float>(Float($0.uv.x), Float($0.uv.y)),
                   color: SIMD4<Float>(1, 1, 1, 1),
                   boneIndex: SIMD4<Float>(Float($0.boneIndex[0]), Float($0.boneIndex[1]), Float($0.boneIndex[2]), Float($0.boneIndex[3])),
                   boneWeight: SIMD4<Float>(Float($0.boneWeight[0]), Float($0.boneWeight[1]), Float($0.boneWeight[2]), Float($0.boneWeight[3])))
        }
        var indices = mesh.indices
        guard let vb = device.makeBuffer(bytes: &verts, length: MemoryLayout<Vertex>.stride * verts.count, options: .storageModeShared),
              let ib = device.makeBuffer(bytes: &indices, length: MemoryLayout<UInt32>.stride * indices.count, options: .storageModeShared) else {
            throw AssetBuildError.noDevice
        }
        return RenderAsset(vertexBuffer: vb, indexBuffer: ib, indexCount: indices.count, texture: texture, boneIDs: bones, hash: layer.contentHash, pixelSize: pixel)
    }
}
