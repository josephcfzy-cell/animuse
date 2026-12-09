import Foundation
import MetalKit
import simd

/// Metal renderer for skinned 2D cut-out layers. Everything (vector art, images) is a textured mesh
/// deformed by up to four bones per layer; unbound layers are simple quads.
final class Renderer: NSObject, MTKViewDelegate {
    weak var viewModel: AppModel?
    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let textureLoader: MTKTextureLoader
    private var pipeline: MTLRenderPipelineState?
    private var sampler: MTLSamplerState?
    let cache = AssetCache()
    private(set) var setupError: String?

    struct ViewTransform {
        var scale: Double
        var center: Vec2
        var width: Double   // pixels
        var height: Double  // pixels
        var rotation: Double = 0   // radians, canvas rotated by a two-finger twist
        var matrix: simd_float4x4 {
            // world → screen: scale about the centre, rotate, then place at the screen centre.
            let s = scale, c = cos(rotation) * s, sn = sin(rotation) * s
            let view = AffineTransform(a: c, b: sn, c: -sn, d: c, tx: width / 2, ty: height / 2)
                * AffineTransform.translation(-center)
            let ortho = AffineTransform(a: 2 / width, b: 0, c: 0, d: -2 / height, tx: -1, ty: 1)
            return (ortho * view).simd4
        }
    }

    /// Nil when the device has no Metal support (should not happen on any iPhone that runs iOS 17).
    static func make() -> Renderer? {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        return Renderer(device: d, queue: q)
    }

    private init(device: MTLDevice, queue: MTLCommandQueue) {
        self.device = device
        commandQueue = queue
        textureLoader = MTKTextureLoader(device: device)
        super.init()
        setup()
    }

    private func setup() {
        do {
            guard let lib = device.makeDefaultLibrary() else { setupError = "default.metallib missing"; return }
            guard let vf = lib.makeFunction(name: "vertex_skinned"),
                  let ff = lib.makeFunction(name: "fragment_textured") else { setupError = "shader functions missing"; return }
            library = lib
            let vd = MTLVertexDescriptor()
            func attr(_ i: Int, _ format: MTLVertexFormat, _ key: PartialKeyPath<Vertex>) {
                let a = MTLVertexAttributeDescriptor()
                a.format = format
                a.offset = MemoryLayout<Vertex>.offset(of: key) ?? 0
                a.bufferIndex = 0
                vd.attributes[i] = a
            }
            attr(0, .float2, \.position)
            attr(1, .float2, \.uv)
            attr(2, .float4, \.color)
            attr(3, .float4, \.boneIndex)
            attr(4, .float4, \.boneWeight)
            vd.layouts[0].stride = MemoryLayout<Vertex>.stride
            vertexDescriptor = vd

            let desc = MTLRenderPipelineDescriptor()
            desc.label = "SkinnedSprite"
            desc.vertexFunction = vf
            desc.fragmentFunction = ff
            desc.vertexDescriptor = vd
            guard let ca = desc.colorAttachments[0] else { setupError = "no colour attachment"; return }
            ca.pixelFormat = .bgra8Unorm
            ca.isBlendingEnabled = true
            ca.sourceRGBBlendFactor = .one
            ca.sourceAlphaBlendFactor = .one
            ca.destinationRGBBlendFactor = .oneMinusSourceAlpha
            ca.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: desc)

            let sd = MTLSamplerDescriptor()
            sd.minFilter = .linear
            sd.magFilter = .linear
            sd.sAddressMode = .clampToEdge
            sd.tAddressMode = .clampToEdge
            sampler = device.makeSamplerState(descriptor: sd)
        } catch {
            setupError = "Metal pipeline: \(error.localizedDescription)"
        }
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func configure(view: MTKView) {
        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        view.isOpaque = false
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
    }

    func draw(in view: MTKView) {
        guard let vm = viewModel else { return }
        let project = vm.project
        cache.update(project: project, revision: vm.revision, device: device, loader: textureLoader)
        guard let drawable = view.currentDrawable, let rpd = view.currentRenderPassDescriptor,
              let cmd = commandQueue.makeCommandBuffer() else { return }
        let pose = vm.pose   // cached per (revision, time) – shared with the SwiftUI overlay
        let size = view.drawableSize
        guard size.width > 0, size.height > 0 else { return }
        let transform = vm.viewTransform(pose: pose, pixelWidth: Double(size.width), pixelHeight: Double(size.height))
        let bg = project.transparentBackground ? HexColor.RGBA(r: 0, g: 0, b: 0, a: 0) : HexColor.parse(project.backgroundHex)
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: bg.r, green: bg.g, blue: bg.b, alpha: bg.a)
        view.isOpaque = !project.transparentBackground
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return }
        if vm.onionSkin { encodeOnion(scene: project, transform: transform, time: vm.currentTime, into: enc) }
        encode(scene: project, pose: pose, transform: transform, into: enc)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    private var blendPipelines: [BlendMode: MTLRenderPipelineState] = [:]
    private var whiteTexture: MTLTexture?
    struct BlendUniforms { var mode: Int32 }

    private func pipeline(for mode: BlendMode) -> MTLRenderPipelineState? {
        if mode == .normal { return pipeline }
        if let p = blendPipelines[mode] { return p }
        guard let vf = try? library?.makeFunction(name: "vertex_skinned"),
              let ff = try? library?.makeFunction(name: "fragment_blend") else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.label = "Blend_\(mode.rawValue)"
        desc.vertexFunction = vf
        desc.fragmentFunction = ff
        desc.vertexDescriptor = vertexDescriptor
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = false   // blending happens in the shader
        guard let p = try? device.makeRenderPipelineState(descriptor: desc) else { return nil }
        blendPipelines[mode] = p
        return p
    }

    private func placeholderTexture() -> MTLTexture? {
        if let t = whiteTexture { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        d.usage = [.shaderRead]
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        let px: [UInt8] = [255, 255, 255, 255]
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: px, bytesPerRow: 4)
        whiteTexture = t
        return t
    }

    private var library: MTLLibrary?
    private var vertexDescriptor: MTLVertexDescriptor?
    private var backgroundKey: Int = 0
    private var backgroundAsset: RenderAsset?

    /// Full-canvas quad textured with the project's background gradient (cached).
    private func backgroundQuad(project: Project) -> RenderAsset? {
        guard let g = project.backgroundGradient else { return nil }
        let key = g.hashValue ^ Int(project.canvasWidth) ^ (Int(project.canvasHeight) << 20)
        if key == backgroundKey, let a = backgroundAsset { return a }
        guard let image = VectorRasterizer.gradientImage(g) else { return nil }
        do {
            let tex = try textureLoader.newTexture(cgImage: image, options: [.SRGB: false])
            let g2 = MeshBuilder.build(bounds: Rect(minX: 0, minY: 0, maxX: project.canvasWidth, maxY: project.canvasHeight), columns: 1, rows: 1, bones: [], mode: .rigid, rest: [:], lengths: [:])
            var verts = g2.vertices.map {
                Vertex(position: SIMD2<Float>(Float($0.position.x), Float($0.position.y)), uv: SIMD2<Float>(Float($0.uv.x), Float($0.uv.y)),
                       color: SIMD4<Float>(1, 1, 1, 1), boneIndex: SIMD4<Float>(0, 0, 0, 0), boneWeight: SIMD4<Float>(0, 0, 0, 0))
            }
            var indices = g2.indices
            guard let vb = device.makeBuffer(bytes: &verts, length: MemoryLayout<Vertex>.stride * verts.count, options: .storageModeShared),
                  let ib = device.makeBuffer(bytes: &indices, length: MemoryLayout<UInt32>.stride * indices.count, options: .storageModeShared) else { return nil }
            let asset = RenderAsset(vertexBuffer: vb, indexBuffer: ib, indexCount: indices.count, texture: tex, boneIDs: [], hash: key, pixelSize: .zero)
            backgroundKey = key
            backgroundAsset = asset
            return asset
        } catch {
            return nil
        }
    }

    func encode(scene project: Project, pose: Pose, transform: ViewTransform, into enc: MTLRenderCommandEncoder, tint: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1), includeBackground: Bool = true) {
        guard let pipeline, let sampler else { return }
        enc.setCullMode(.none)
        enc.setFragmentSamplerState(sampler, index: 0)
        var proj = transform.matrix
        var identity = matrix_identity_float4x4
        let white = placeholderTexture()
        if includeBackground, let bg = backgroundQuad(project: project) {
            enc.setRenderPipelineState(pipeline)
            var uniforms = LayerUniforms(layerMatrix: matrix_identity_float4x4, tint: SIMD4<Float>(1, 1, 1, 1), maskRect: SIMD4<Float>(0, 0, 0, 0), maskMatrix: matrix_identity_float4x4)
            enc.setVertexBuffer(bg.vertexBuffer, offset: 0, index: 0)
            enc.setVertexBytes(&proj, length: MemoryLayout<simd_float4x4>.stride, index: 1)
            enc.setVertexBytes(&identity, length: MemoryLayout<simd_float4x4>.stride, index: 2)
            enc.setVertexBytes(&uniforms, length: MemoryLayout<LayerUniforms>.stride, index: 3)
            enc.setFragmentTexture(bg.texture, index: 0)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: bg.indexCount, indexType: .uint32, indexBuffer: bg.indexBuffer, indexBufferOffset: 0)
        }
        for layer in project.sortedLayers {
            guard pose.isVisible(layer), let asset = cache.asset(for: layer.id) else { continue }
            let opacity = Float(max(0, min(1, pose.effectiveOpacity(layer)))) * tint.w
            let base = (pose.layerTransform[layer.id] ?? .identity).simd4
            var palette = asset.boneIDs.map { pose.skinMatrix(forBone: $0).simd4 }
            while palette.count < 4 { palette.append(matrix_identity_float4x4) }
            // Mask: another renderable layer's alpha stencils this one (its rest-space rectangle, animated transform applied).
            var maskRect = SIMD4<Float>(0, 0, 0, 0)
            var maskMatrix = matrix_identity_float4x4
            var maskTexture = white
            if let mid = layer.maskLayerID, let ml = project.layer(mid), let ma = cache.asset(for: mid) {
                let b = ml.meshSpec().bounds
                maskRect = SIMD4<Float>(Float(b.minX), Float(b.minY), Float(b.width), Float(b.height))
                let m = (pose.layerTransform[mid] ?? .identity)
                maskMatrix = m.inverted.simd4
                maskTexture = ma.texture
            }
            let mode = layer.blendMode ?? .normal
            if layer.kind == .particle, let instances = pose.particleTransforms[layer.id] {
                for inst in instances {
                    var uniforms = LayerUniforms(layerMatrix: base * inst.transform.simd4, tint: SIMD4<Float>(tint.x, tint.y, tint.z, opacity * Float(inst.opacity)), maskRect: maskRect, maskMatrix: maskMatrix)
                    drawAsset(asset, mode: mode, proj: &proj, palette: &palette, uniforms: &uniforms, mask: maskTexture, into: enc)
                }
                continue
            }
            var uniforms = LayerUniforms(layerMatrix: base, tint: SIMD4<Float>(tint.x, tint.y, tint.z, opacity), maskRect: maskRect, maskMatrix: maskMatrix)
            drawAsset(asset, mode: mode, proj: &proj, palette: &palette, uniforms: &uniforms, mask: maskTexture, into: enc)
        }
    }

    private func drawAsset(_ asset: RenderAsset, mode: BlendMode, proj: inout simd_float4x4, palette: inout [simd_float4x4], uniforms: inout LayerUniforms, mask: MTLTexture?, into enc: MTLRenderCommandEncoder) {
        let state = pipeline(for: mode) ?? pipeline
        guard let state else { return }
        enc.setRenderPipelineState(state)
        enc.setVertexBuffer(asset.vertexBuffer, offset: 0, index: 0)
        enc.setVertexBytes(&proj, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        enc.setVertexBytes(&palette, length: MemoryLayout<simd_float4x4>.stride * palette.count, index: 2)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<LayerUniforms>.stride, index: 3)
        enc.setFragmentTexture(asset.texture, index: 0)
        enc.setFragmentTexture(mask, index: 1)
        if state !== pipeline {
            var blend = BlendUniforms(mode: Int32(modeIndex(mode)))
            enc.setFragmentBytes(&blend, length: MemoryLayout<BlendUniforms>.stride, index: 0)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<LayerUniforms>.stride, index: 1)
        }
        enc.drawIndexedPrimitives(type: .triangle, indexCount: asset.indexCount, indexType: .uint32,
                                  indexBuffer: asset.indexBuffer, indexBufferOffset: 0)
    }

    private func modeIndex(_ mode: BlendMode) -> Int {
        switch mode {
        case .normal: return 0
        case .multiply: return 1
        case .screen: return 2
        case .add: return 3
        case .darken: return 4
        case .lighten: return 5
        }
    }

    /// Reads the pixels of an offscreen render (RGBA8 premultiplied) for GIF/APNG export.
    func renderPixels(project: Project, time: Double, width: Int, height: Int) -> [UInt8]? {
        guard let tex = renderOffscreen(project: project, time: time, width: width, height: height) else { return nil }
        var out = [UInt8](repeating: 0, count: width * height * 4)
        tex.getBytes(&out, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        // Metal textures are top-down in this configuration; rows are already in image order.
        return out
    }

    /// Builds GPU assets for the project off the main thread so the first frame after a big change does not stall.
    @MainActor func prewarm(project: Project) {
        cache.prewarm(project: project, revision: 0, device: device, loader: textureLoader)
    }

    /// Ghost frames before/after the playhead (Moho onion skin), tinted red (past) / green-blue (future).
    @MainActor func encodeOnion(scene project: Project, transform: ViewTransform, time t: Double, into enc: MTLRenderCommandEncoder) {
        let frame = 1.0 / Double(max(1, project.fps))
        let count = max(1, min(6, viewModel?.onionFrames ?? 2))
        let strength = Float(max(0.05, min(1, viewModel?.onionOpacity ?? 0.3)))
        var ks: [Int] = []
        for k in 1...count { ks.append(-k); ks.append(k) }
        for k in ks {
            let tt = t + Double(k) * frame
            guard tt >= 0, tt <= project.duration else { continue }
            let pose = Pose(project: project, time: tt)
            let alpha = strength * (abs(k) == 1 ? 1.0 : 0.55)
            let tint: SIMD4<Float> = k < 0 ? SIMD4<Float>(1, 0.55, 0.55, alpha) : SIMD4<Float>(0.6, 0.85, 1, alpha)
            encode(scene: project, pose: pose, transform: transform, into: enc, tint: tint, includeBackground: false)
        }
    }

    // MARK: Offscreen (export)

    /// Builds all GPU assets once (the exporter calls this before rendering frames).
    func prepare(project: Project) {
        cache.invalidate()
        cache.update(project: project, revision: 1, device: device, loader: textureLoader, synchronous: true)
    }

    func renderOffscreen(project: Project, time: Double, width: Int, height: Int) -> MTLTexture? {
        if cache.lastRevision < 0 { prepare(project: project) }
        let desc = MTLTextureDescriptor()
        desc.textureType = .type2D
        desc.pixelFormat = .bgra8Unorm
        desc.width = width
        desc.height = height
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc), let cmd = commandQueue.makeCommandBuffer() else { return nil }
        let rpd = MTLRenderPassDescriptor()
        let bg = project.transparentBackground ? HexColor.RGBA(r: 0, g: 0, b: 0, a: 0) : HexColor.parse(project.backgroundHex)
        guard let ca = rpd.colorAttachments[0] else { return nil }
        ca.texture = tex
        ca.loadAction = .clear
        ca.clearColor = MTLClearColor(red: bg.r, green: bg.g, blue: bg.b, alpha: bg.a)
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return nil }
        let pose = Pose(project: project, time: time)
        let transform = ViewTransform(scale: Double(width) / project.canvasWidth,
                                      center: Vec2(project.canvasWidth / 2, project.canvasHeight / 2),
                                      width: Double(width), height: Double(height))
        encode(scene: project, pose: pose, transform: transform, into: enc)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        return tex
    }

    /// BGRA bytes, row 0 = top.
    static func readBytes(from tex: MTLTexture) -> [UInt8]? {
        let w = tex.width, h = tex.height, bpr = w * 4
        var bytes = [UInt8](repeating: 0, count: bpr * h)
        tex.getBytes(&bytes, bytesPerRow: bpr, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return bytes
    }
}
