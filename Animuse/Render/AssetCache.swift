import Foundation
import CoreImage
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

/// Mirrors LayerUniforms in Shaders.metal (float4x4, float4 → 80 bytes).
struct LayerUniforms {
    var layerMatrix: simd_float4x4
    var tint: SIMD4<Float>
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
        if shape.pointColors != nil {
            if let texture = PointColorSurface(shape), let image = UIImage(data:texture.png)?.cgImage {
                cg.saveGState()
                cg.addPath(path)
                cg.clip()
                cg.setAlpha(CGFloat(shape.opacity*fill.a))
                let box = texture.box.cgRect, m = texture.toLayer
                cg.concatenate(CGAffineTransform(a:m.a,b:m.b,c:m.c,d:m.d,tx:m.tx,ty:m.ty))
                cg.translateBy(x:box.minX,y:box.maxY)
                cg.scaleBy(x:1,y:-1)
                cg.draw(image,in:CGRect(origin:.zero,size:box.size))
                cg.restoreGState()
            }
        } else if let grad = shape.gradient, let stops = grad.stops, stops.count >= 2 {
            // Multi-stop / radial gradients (SVG imports). Coordinates are in the shape's bounding-box units.
            let b = path.boundingBoxOfPath
            let cs = CGColorSpaceCreateDeviceRGB()
            let locations: [CGFloat] = stops.map { CGFloat(max(0, min(1, $0.offset))) }
            if let cgGrad = CGGradient(colorsSpace: cs, colors: stops.map { uiColor($0.hex).cgColor } as CFArray, locations: locations) {
                cg.addPath(path)
                cg.clip()
                // SVG objectBoundingBox scales the whole gradient space, not
                // just the endpoints. This matters on non-square diagonal fills.
                cg.saveGState()
                cg.translateBy(x: b.minX, y: b.minY)
                cg.scaleBy(x: max(0.000001, b.width), y: max(0.000001, b.height))
                if grad.isRadial {
                    let c = grad.start ?? Vec2(0.5, 0.5), f = grad.radialFocus
                    cg.drawRadialGradient(cgGrad, startCenter: CGPoint(x: f.x, y: f.y), startRadius: 0,
                                          endCenter: CGPoint(x: c.x, y: c.y), endRadius: CGFloat(max(0.001, grad.radius ?? 0.5)),
                                          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                } else {
                    let s = grad.start ?? Vec2(0, 0.5), e = grad.end ?? Vec2(1, 0.5)
                    cg.drawLinearGradient(cgGrad,
                                          start: CGPoint(x: s.x, y: s.y),
                                          end: CGPoint(x: e.x, y: e.y),
                                          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                cg.restoreGState()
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
    static func rasterize(_ source: VectorArt, effects: LayerEffects = LayerEffects(), scale: CGFloat = 2,
                          jointFill: JointFill? = nil) -> Raster? {
        guard let art = try? source.resolvingLiquidShapes(), !art.isEmpty, art.bounds.width > 0.5, art.bounds.height > 0.5 else { return nil }
        let w = art.bounds.width, h = art.bounds.height
        let pad = effects.padding
        let total = Vec2(w + pad * 2, h + pad * 2)
        guard let surface = RasterSurface(designSize: total, requestedScale: Double(scale)) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = surface.scale
        format.opaque = false
        format.prefersExtendedRange = false
        let renderer = UIGraphicsImageRenderer(size: surface.size, format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: -art.bounds.minX + pad, y: -art.bounds.minY + pad)
            cg.setShouldAntialias(true)
            cg.interpolationQuality = .high
            if let fill = jointFill {
                guard art.shapes.count == 1, let disc = art.shapes.first else { return }
                cg.addPath(cgPath(for: disc))
                cg.clip()
                let m = fill.sourceToPatch
                cg.concatenate(CGAffineTransform(a:m.a,b:m.b,c:m.c,d:m.d,tx:m.tx,ty:m.ty))
                for shape in fill.painted.shapes { draw(shape, in: cg) }
                return
            }
            if effects.animated {
                for shape in art.shapes { draw(shape,in:cg) }
                return
            }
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
        if effects.animated { return silhouette(cg0,effects,scale:Double(surface.scale),size:Vec2(w,h)) }
        var cg = cg0
        if effects.blur > 0, let blurred = Self.blur(cg, radius: effects.blur * Double(surface.scale)) { cg = blurred }
        return Raster(image: cg, pad: pad, size: Vec2(w, h))
    }

    /// Draws an imported image (with optional effects) into a padded bitmap.
    static func rasterize(image: CGImage, effects: LayerEffects = LayerEffects(), maxSide: Double, designSize: Vec2? = nil) -> Raster? {
        let w = Double(image.width), h = Double(image.height)
        guard w > 0, h > 0, maxSide.isFinite, maxSide > 0 else { return nil }
        let fit = min(1.0, maxSide / max(w, h))
        let size = effects.animated ? (designSize ?? Vec2(w*fit,h*fit)) : Vec2(w*fit,h*fit)
        guard size.x > 0, size.y > 0 else { return nil }
        let pad = effects.padding
        let total = Vec2(size.x + pad * 2, size.y + pad * 2)
        let scale = effects.animated ? min(2,maxSide / max(size.x,size.y)) : 1
        guard let surface = RasterSurface(designSize: total, requestedScale: scale) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = surface.scale
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: surface.size, format: format).image { ctx in
            let cg = ctx.cgContext
            if effects.animated || effects.outline {
                UIImage(cgImage:image).draw(in:CGRect(x:pad,y:pad,width:size.x,height:size.y))
                return
            }
            if effects.glow {
                cg.setShadow(offset: .zero, blur: CGFloat(effects.glowRadius), color: uiColor(effects.glowColorHex).cgColor)
                UIImage(cgImage:image).draw(in: CGRect(x: pad, y: pad, width: size.x, height: size.y))
            }
            if effects.shadow { cg.setShadow(offset: CGSize(width: effects.shadowOffset.x, height: effects.shadowOffset.y), blur: CGFloat(effects.shadowBlur), color: uiColor(effects.shadowColorHex).cgColor) }
            else { cg.setShadow(offset: .zero, blur: 0, color: nil) }
            UIImage(cgImage:image).draw(in: CGRect(x: pad, y: pad, width: size.x, height: size.y))
        }
        guard let cg0 = img.cgImage else { return nil }
        if effects.animated || effects.outline { return silhouette(cg0,effects,scale:Double(surface.scale),size:size) }
        var cg = cg0
        if effects.blur > 0, let blurred = Self.blur(cg, radius: effects.blur * Double(surface.scale)) { cg = blurred }
        return Raster(image: cg, pad: pad, size: size)
    }

    /// Renders a text layer. The layer bounds are a rough estimate; the real glyph size is measured here
    /// and returned so the mesh can be built to match.
    static func rasterizeText(_ spec: TextSpec, bounds: Rect, effects: LayerEffects = LayerEffects()) -> Raster? {
        var font = UIFont.systemFont(ofSize: CGFloat(spec.fontSize), weight: spec.bold ? .bold : .regular)
        let family = spec.fontFamily.trimmingCharacters(in: .whitespacesAndNewlines)
        if !family.isEmpty {
            if let named = UIFont(name: family, size: CGFloat(spec.fontSize)) { font = named }
            else if let named = UIFont(name: family + (spec.bold ? "-Bold" : "-Regular"), size: CGFloat(spec.fontSize)) { font = named }
        }
        if spec.italic, let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            font = UIFont(descriptor: descriptor, size: CGFloat(spec.fontSize))
        }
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
        let pad = effects.padding
        let total = Vec2(size.x + pad * 2, size.y + pad * 2)
        guard let surface = RasterSurface(designSize: total, requestedScale: 2) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = surface.scale
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: surface.size, format: format).image { ctx in
            let cg = ctx.cgContext
            if effects.animated || effects.outline {
                str.draw(with:CGRect(x:pad,y:pad,width:size.x,height:size.y),options:[.usesLineFragmentOrigin,.usesFontLeading],context:nil)
                return
            }
            if effects.glow {
                cg.setShadow(offset: .zero, blur: CGFloat(effects.glowRadius), color: uiColor(effects.glowColorHex).cgColor)
                str.draw(in: CGRect(x: pad, y: pad, width: size.x, height: size.y))
            }
            if effects.shadow { cg.setShadow(offset: CGSize(width: effects.shadowOffset.x, height: effects.shadowOffset.y), blur: CGFloat(effects.shadowBlur), color: uiColor(effects.shadowColorHex).cgColor) }
            else { cg.setShadow(offset: .zero, blur: 0, color: nil) }
            str.draw(with: CGRect(x: pad, y: pad, width: size.x, height: size.y), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        guard let cg = img.cgImage else { return nil }
        if effects.animated || effects.outline { return silhouette(cg,effects,scale:Double(surface.scale),size:size) }
        let blurred = effects.blur > 0 ? Self.blur(cg, radius: effects.blur * Double(surface.scale)) : nil
        return Raster(image: blurred ?? cg, pad: pad, size: size)
    }

    /// Build the effect from the *whole-layer* alpha, not the PNG's bounding box,
    /// individual vector strokes or the font's fill color. Retain transparent
    /// padding until after the final blur. Never fall back to a stale texture.
    private static func silhouette(_ image:CGImage, _ fx:LayerEffects, scale:Double, size:Vec2) -> Raster? {
        let input = CIImage(cgImage:image)
        let box = input.extent
        func tint(_ matte:CIImage, _ hex:String) -> CIImage {
            let c = HexColor.parse(hex)
            let ink = CIImage(color:CIColor(red:c.r,green:c.g,blue:c.b,alpha:c.a)).cropped(to:box)
            return ink.applyingFilter("CISourceInCompositing",parameters:[kCIInputBackgroundImageKey:matte])
        }
        func soft(_ source:CIImage,_ radius:Double) -> CIImage {
            guard radius*scale > 0.01 else { return source }
            return source.applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:radius*scale*0.5]).cropped(to:box)
        }
        var stack = input
        if fx.outline {
            let edge = input.applyingFilter("CIMorphologyMaximum",parameters:[kCIInputRadiusKey:fx.outlineWidth*scale]).cropped(to:box)
            stack = stack.composited(over:tint(edge,fx.outlineColorHex))
        }
        if fx.glow { stack = stack.composited(over:tint(soft(input,fx.glowRadius),fx.glowColorHex)) }
        if fx.shadow {
            let v = fx.shadowOffset * scale
            let shade = soft(input,fx.shadowBlur).transformed(by:CGAffineTransform(translationX:v.x,y:-v.y))
            stack = stack.composited(over:tint(shade,fx.shadowColorHex))
        }
        guard let output = blurContext.createCGImage(soft(stack,fx.blur),from:box) else { return nil }
        return Raster(image:output,pad:fx.padding,size:size)
    }

    // CIContext is reusable; filters and their mutable inputs remain local to each build.
    private static let blurContext = CIContext(options: [.cacheIntermediates: false])

    static func blur(_ image: CGImage, radius: Double) -> CGImage? {
        guard radius > 0.3, let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let out = filter.outputImage else { return nil }
        // The raster already includes the blur padding; do not stretch an expanded extent over its mesh.
        let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let cg = blurContext.createCGImage(out, from: extent) else { return nil }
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

    /// The SDR shader samples UNORM *code values*. Do not pass a tagged
    /// Display P3 (or extended/gray) bitmap to it and call those values sRGB.
    /// Convert the final, already size-bounded raster with Core Graphics
    /// before uploading; assigning a new profile without conversion is wrong.
    static func workingImage(_ image: CGImage) -> CGImage? {
        guard image.width > 0, image.height > 0,
              let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        if image.bitsPerComponent == 8, image.bitsPerPixel == 32,
           let name = image.colorSpace?.name, name == CGColorSpace.sRGB,
           image.alphaInfo == .premultipliedFirst || image.alphaInfo == .premultipliedLast {
            return image
        }
        let bitmap = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: srgb, bitmapInfo: bitmap) else { return nil }
        context.setRenderingIntent(.relativeColorimetric)
        context.interpolationQuality = .none
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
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
    let meshBounds: Rect
    let pixelSize: CGSize

    init(vertexBuffer: MTLBuffer, indexBuffer: MTLBuffer, indexCount: Int, texture: MTLTexture, boneIDs: [UUID], meshBounds: Rect, pixelSize: CGSize) {
        self.vertexBuffer = vertexBuffer; self.indexBuffer = indexBuffer; self.indexCount = indexCount
        self.texture = texture; self.boneIDs = boneIDs; self.meshBounds = meshBounds; self.pixelSize = pixelSize
    }
}

enum AssetBuildError: Error { case noDevice, noImage, textureFailed(Error), missingAsset }

final class AssetCache {
    private let store = RenderAssetStore<RenderAsset>()
    private let effectStore = RenderAssetStore<RenderAsset>()
    private let pointStore = RenderAssetStore<RenderAsset>()
    // One source may be drawn in full and sampled both ways in a single frame.
    private let fillStore = RenderAssetStore<RenderAsset>()
    private let queue = DispatchQueue(label: "animuse.assets", qos: .userInitiated)
    // A renderer is driven by the main thread (preview) or a single export. Workers only touch store.
    private(set) var lastRevision: Int = -1
    var onAssetReady: (@MainActor () -> Void)?
    var buildCount: Int { store.buildCount }
    var cachedCount: Int { store.cachedCount }
    func isPending(_ id: UUID) -> Bool { store.isPending(id) }
    func asset(for id: UUID) -> RenderAsset? { store.asset(for: id) }
    /// Keep unchanged textures, but compare their exact RenderInputs on
    /// the next draw even during an in-progress edit with the same revision.
    func recheckInputs() { lastRevision = -1 }
    func invalidate() {
        lastRevision = -1
        store.retainOnly([])
        pointStore.retainOnly([])
        effectStore.retainOnly([])
        fillStore.retainOnly([])
    }

    /// Export builds synchronously. The editor reuses its existing pose for the rest transforms.
    func update(project: Project, revision: Int, device: MTLDevice, loader: MTKTextureLoader,
                synchronous: Bool = false, boneRest: [UUID: AffineTransform]? = nil,
                assetIDs: Set<UUID>? = nil) {
        guard revision != lastRevision || synchronous else { return }
        lastRevision = revision
        let layers = project.layers.filter { layer in
            layer.isRenderable && (assetIDs?.contains(layer.id) ?? true)
        }
        store.retainOnly(Set(layers.map { $0.id }))
        let switchIDs = VectorSwitchInterpolation.sampledIDs(in: project)
        pointStore.retainOnly(Set(layers.lazy.filter {
            $0.samplesVectorGeometry || switchIDs.contains($0.id)
        }.map { $0.id }))
        effectStore.retainOnly(Set(layers.lazy.filter { $0.hasDynamicEffects }.map { $0.id }))
        var fillIDs = Set<UUID>()
        for item in project.layers {
            for entry in item.maskStencils where entry.excludeStrokes == true { fillIDs.insert(entry.source) }
            for rule in item.memberMask?.rules ?? [] where rule.excludeStrokes == true { fillIDs.insert(rule.child) }
        }
        fillStore.retainOnly(fillIDs)
        schedule(layers, in: project, boneRest: boneRest, device: device, loader: loader, synchronous: synchronous)
    }

    func refreshStereoTextures(for ids: Set<UUID>, in project: Project, boneRest: [UUID: AffineTransform],
                               device: MTLDevice, loader: MTKTextureLoader) {
        let layers = project.layers.filter { ids.contains($0.id) && $0.kind == .image }
        schedule(layers,in:project,boneRest:boneRest,device:device,loader:loader,synchronous:true)
    }

    func prewarm(project: Project, device: MTLDevice, loader: MTKTextureLoader) {
        let layers = project.layers.filter { $0.kind == .image || $0.kind == .text }
        schedule(layers, in: project, boneRest: nil, device: device, loader: loader, synchronous: false)
    }

    private func schedule(_ layers: [Layer], in project: Project, boneRest: [UUID: AffineTransform]?,
                          device: MTLDevice, loader: MTKTextureLoader, synchronous: Bool) {
        guard !layers.isEmpty else { return }
        let skinned = layers.contains { !$0.boundBoneIDs.isEmpty }
        let rest = skinned ? (boneRest ?? Pose(project: project, time: 0).boneRest) : [:]
        let lengths = Dictionary(project.bones.map { ($0.id, $0.length) }, uniquingKeysWith: { first, _ in first })
        let images = Dictionary(project.assets.map { ($0.id, $0.pngBase64) }, uniquingKeysWith: { first, _ in first })
        for layer in layers {
            let inputs = RenderInputs(layer: layer, images: images, rest: rest, lengths: lengths)
            guard let ticket = store.reserve(id: layer.id, inputs: inputs, synchronous: synchronous) else { continue }
            if !synchronous && (layer.kind == .image || layer.kind == .text) {
                // Superseded jobs release their inputs before reaching the head of the queue.
                queue.async { [weak self, weak ticket] in
                    guard let self, let ticket else { return }
                    let asset = autoreleasepool { try? self.build(ticket.inputs, device: device, loader: loader) }
                    if self.store.finish(ticket, with: asset) {
                        DispatchQueue.main.async { [weak self] in self?.onAssetReady?() }
                    }
                }
            } else {
                let asset = autoreleasepool { try? build(inputs, device: device, loader: loader) }
                store.finish(ticket, with: asset)
            }
        }
    }

    /// Never edit a GPU resource in place: ghost, current and earlier export frames
    /// may be in flight together. Reuse a held pose only when all raster inputs match.
    func pointAsset(layer: Layer, pose: Pose, device: MTLDevice, loader: MTKTextureLoader,
                    excludingStrokes: Bool = false) -> RenderAsset? {
        guard let inputs = RenderInputs.pointFrame(layer: layer, pose: pose, excludingStrokes: excludingStrokes) else { return nil }
        let frames = excludingStrokes ? fillStore : pointStore
        if let ticket = frames.reserve(id: layer.id, inputs: inputs, synchronous: true) {
            let asset = autoreleasepool { try? build(inputs, device: device, loader: loader) }
            guard frames.finish(ticket, with: asset) else { return nil }
        }
        return frames.asset(for: layer.id)
    }

    func effectAsset(layer:Layer, pose:Pose, device:MTLDevice, loader:MTKTextureLoader) -> RenderAsset? {
        guard let inputs = RenderInputs.effectFrame(layer:layer,pose:pose) else { return nil }
        if let ticket = effectStore.reserve(id:layer.id,inputs:inputs,synchronous:true) {
            let asset = autoreleasepool { try? build(inputs,device:device,loader:loader) }
            guard effectStore.finish(ticket,with:asset) else { return nil }
        }
        return effectStore.asset(for:layer.id)
    }

    private func build(_ layer: RenderInputs, device: MTLDevice, loader: MTKTextureLoader) throws -> RenderAsset {
        let effects = layer.effects
        var raster: VectorRasterizer.Raster?
        switch layer.kind {
        case .vector, .particle:
            guard let art = layer.art else { throw AssetBuildError.noImage }
            raster = VectorRasterizer.rasterize(art, effects: effects, jointFill: layer.jointFill)
        case .image:
            guard let png = layer.pngBase64 else { throw AssetBuildError.missingAsset }
            guard let base = VectorRasterizer.image(fromBase64: png) else { throw AssetBuildError.noImage }
            raster = VectorRasterizer.rasterize(image: base, effects: effects, maxSide: min(2048, max(layer.bounds.width, layer.bounds.height) * 2), designSize:Vec2(layer.bounds.width,layer.bounds.height))
        case .text:
            guard let spec = layer.text else { throw AssetBuildError.noImage }
            raster = VectorRasterizer.rasterizeText(spec, bounds: layer.bounds, effects: effects)
        default:
            throw AssetBuildError.noImage
        }
        guard let r = raster, let image = VectorRasterizer.workingImage(r.image) else {
            throw AssetBuildError.noImage
        }
        let pixel = CGSize(width: image.width, height: image.height)
        // Mesh covers the padded raster so glow / shadows stay inside the textured quad.
        // Sampling density must not resize an imported PNG. Its design
        // rectangle is the same as in the HTML and still-image exporters.
        let rasterBounds = Rect(center: layer.bounds.center, size: Vec2(r.size.x + r.pad * 2, r.size.y + r.pad * 2))
        let meshBounds = layer.boundMesh ?? (layer.kind == .image && !layer.bounds.isEmpty
            ? layer.bounds.insetBy(-r.pad,-r.pad) : rasterBounds)
        let texture: MTLTexture
        do {
            texture = try loader.newTexture(cgImage: image, options: [.SRGB: false])
        } catch {
            throw AssetBuildError.textureFailed(error)
        }
        let mesh = MeshBuilder.build(bounds: meshBounds, columns: layer.columns, rows: layer.rows,
                                     bones: layer.boneIDs, mode: layer.bindingMode, rest: layer.rest,
                                     lengths: layer.lengths, overrides: layer.overrides)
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
        return RenderAsset(vertexBuffer: vb, indexBuffer: ib, indexCount: indices.count, texture: texture, boneIDs: layer.boneIDs, meshBounds: meshBounds, pixelSize: pixel)
    }
}
