import Foundation
import MetalKit
import ImageIO
import QuartzCore
import simd

extension Pose {
    /// A new exposure is a nil-art vector; an erased drawing can instead
    /// retain an empty VectorArt. Both intentionally contribute no pixels.
    /// Missing pictures, malformed drawing sources and interpolated switch
    /// artwork must still go through the normal asset checks.
    func isBlankRenderDrawing(_ layer: Layer) -> Bool {
        guard layer.kind == .vector, switchDrawings[layer.id] == nil,
              layer.jointPatch == nil, !layer.hasPointKeys, !layer.hasSmartShapes else { return false }
        if let art = layer.art { return art.isEmpty }
        return layer.assetID == nil && (layer.tags.contains(CelExposure.drawingTag) || layer.bounds == .zero)
    }
}

/// Metal renderer for skinned 2D cut-out layers. Everything (vector art, images) is a textured mesh
/// deformed by up to four bones per vertex; unbound layers are simple quads.
final class Renderer: NSObject, MTKViewDelegate {
    weak var viewModel: AppModel?
    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let textureLoader: MTKTextureLoader
    private var pipeline: MTLRenderPipelineState?
    private var sampler: MTLSamplerState?
    let cache = AssetCache()
    @MainActor private(set) lazy var previewFrames = PreviewFrameCache<MTLTexture>()
    private var incompleteFrame = false

    @MainActor func projectDidChange() {
        previewFrames.clear()
        cache.recheckInputs()
    }
    private let canvases = NSHashTable<MTKView>.weakObjects()
    private var drawOrder: [Layer] = []
    private var readbackTexture: MTLTexture?
    // Serial, renderer-local export selection. Never change project visibility:
    // siblings may drive a switch, mask, joint patch or tracking transform.
    private var soloPlate: UUID?
    private var depthCompositor: MultiplaneCompositor?
    private var failedPointFrame = false
    private var failedComposite = false
    private var checkedPupilPlates:[UUID:(bytes:String,valid:Bool)] = [:]

    private func frameAsset(_ layer: Layer, pose: Pose) -> RenderAsset? {
        if layer.hasDynamicEffects {
            let source = pose.layerAt(layer.id) ?? layer
            guard let base = cache.effectAsset(layer:source,pose:pose,device:device,loader:textureLoader) else {
                failedPointFrame = true; return nil
            }
            if source.samplesTextureMesh {
                guard let warped = curvedImage(base,layer:source,pose:pose) else { failedPointFrame = true; return nil }
                return warped
            }
            return base
        }
        if layer.samplesTextureMesh {
            guard let base = cache.asset(for: layer.id),
                  let warped = curvedImage(base, layer: layer, pose: pose) else {
                failedPointFrame = true
                return nil
            }
            return warped
        }
        guard layer.samplesVectorGeometry || pose.switchDrawings[layer.id] != nil else {
            let asset = cache.asset(for: layer.id)
            if asset == nil && layer.art?.hasLiquidShapes == true { failedPointFrame = true }
            return asset
        }
        let source = pose.layerAt(layer.id) ?? layer
        let asset = cache.pointAsset(layer: source, pose: pose, device: device, loader: textureLoader)
        if asset == nil { failedPointFrame = true }
        return asset
    }
    /// Reuse the PNG texture but never mutate in-flight vertex memory. We
    /// already evaluated the original painted skin, so the shader receives
    /// zero weights and must not apply the bone palette a second time.
    private func curvedImage(_ base: RenderAsset, layer: Layer, pose: Pose) -> RenderAsset? {
        let pad = layer.effectSettings.padding
        let b = layer.kind == .text ? base.meshBounds : layer.bounds.insetBy(-pad,-pad)
        guard let grid = try? CurverImageGrid(layer:layer,pose:pose,padded:b) else { return nil }
        var vertices = zip(grid.vertices,grid.uv).map { p, uv in
            Vertex(position: SIMD2<Float>(Float(p.x), Float(p.y)),
                   uv: SIMD2<Float>(Float(uv.x), Float(uv.y)),
                   color: SIMD4<Float>(1,1,1,1), boneIndex:.zero, boneWeight:.zero)
        }
        var indices = grid.indices
        guard let vb = device.makeBuffer(bytes: &vertices, length: MemoryLayout<Vertex>.stride * vertices.count, options: .storageModeShared),
              let ib = device.makeBuffer(bytes: &indices, length: MemoryLayout<UInt32>.stride * indices.count, options: .storageModeShared)
        else { return nil }
        return RenderAsset(vertexBuffer:vb, indexBuffer:ib, indexCount:indices.count, texture:base.texture,
                           boneIDs:[], meshBounds:b, pixelSize:base.pixelSize)
    }

    private var shotTextureWindow: ShotTextureWindow?
    /// Layers that need their original still back when the next readback no
    /// longer selects them (including direct stencil references).
    private var stereoMeshTextures = Set<UUID>()
    private var shotTextureIDs: Set<UUID>?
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
        cache.onAssetReady = { [weak self] in
            self?.previewFrames.clear()
            self?.canvases.allObjects.forEach { $0.setNeedsDisplay() }
        }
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
            if sampler == nil { setupError = "Metal sampler unavailable" }
        } catch {
            setupError = "Metal pipeline: \(error.localizedDescription)"
        }
    }

    // MARK: MTKViewDelegate

    @MainActor func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        previewFrames.clear()
        view.setNeedsDisplay()
    }

    @MainActor func configure(view: MTKView) {
        canvases.add(view)
        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        // Same display-referred sRGB contract as texture upload and export.
        // Core Animation handles conversion to the attached display.
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.isOpaque = false
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        // AppModel already publishes the playback clock. A second continuous display
        // loop redrew idle scenes (including every onion-skin pose) at 60 Hz.
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.framebufferOnly = true
    }

    @MainActor func draw(in view: MTKView) {
        guard let vm = viewModel else { return }
        let project = vm.project
        let size = view.drawableSize
        guard size.width > 0, size.height > 0 else { return }
        let sample = vm.previewFrame
        // Blits require a readable/writable drawable. Keep the optimized
        // framebuffer-only path for stills, onion skin and ordinary playback.
        let renderOnly = sample == nil
        if view.framebufferOnly != renderOnly { view.framebufferOnly = renderOnly }
        guard let rpd = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cmd = commandQueue.makeCommandBuffer() else { return }
        let target = drawable.texture
        let usable = sample != nil && CGFloat(target.width) == size.width && CGFloat(target.height) == size.height &&
            rpd.colorAttachments[0].texture === target && setupError == nil
        if usable, let sample {
            previewFrames.prepare(.init(document:vm.documentEpoch, revision:vm.revision, clock:project.frameClock,
                                        width:target.width, height:target.height, zoom:vm.viewZoom,
                                        center:vm.viewCenter, rotation:vm.viewRotation))
            if encodePreviewBlit(frame:sample.frame, target:target, command:cmd, capture:false) {
                cmd.present(drawable)
                cmd.commit()
                return
            }
        }
        let pose = vm.canvasPose
        if cache.lastRevision != vm.revision { drawOrder = project.renderOrder }
        cache.update(project: project, revision: vm.revision, device: device, loader: textureLoader, boneRest: pose.boneRest)
        let transform = vm.viewTransform(pose: pose, pixelWidth: Double(size.width), pixelHeight: Double(size.height))
        let bg = project.transparentBackground ? HexColor.RGBA(r: 0, g: 0, b: 0, a: 0) : HexColor.parse(project.backgroundHex)
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].storeAction = .store
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: bg.r, green: bg.g, blue: bg.b, alpha: bg.a)
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return }
        resetFrame()
        // An opaque gradient must be below, not on top of, the ghost frames.
        encodeBackground(project: project, transform: transform, into: enc)
        var canvas = enc
        if vm.onionSkin {
            guard let next = encodeOnion(scene:project, transform:transform, time:vm.currentTime,
                                         into:enc, destination:rpd, command:cmd) else {
                if setupError == nil { setupError = "合成组参考帧失败，请检查层级、蒙版和画面尺寸。" }
                return
            }
            canvas = next
        }
        guard finishFrame(pose: pose, transform: transform, initial: canvas,
                          destination: rpd, command: cmd) else { return }
        if failedComposite { setupError = "合成失败：请检查蒙版素材、骨骼绑定或 Metal 支持。"; return }
        if failedPointFrame { setupError = "节点动画或液态合成失败，请简化矢量路径或缩小画布"; return }
        // Never publish a placeholder while a visible image or text layer
        // is still loading. Only the fully composited Metal canvas is copied;
        // SwiftUI overlays, export and readback never enter this cache.
        if usable, !incompleteFrame, let sample {
            _ = encodePreviewBlit(frame:sample.frame, target:target, command:cmd, capture:true)
        }
        cmd.present(drawable)
        cmd.commit()
    }

    /// Queue completion, not CPU encoding, is the publication barrier. The
    /// presenter must commit this buffer after a successful encode.
    @MainActor func encodePreviewBlit(frame:Int, target:MTLTexture, command:MTLCommandBuffer, capture:Bool) -> Bool {
        let frames = previewFrames
        guard !target.isFramebufferOnly, target.pixelFormat == .bgra8Unorm,
              target.sampleCount == 1, target.textureType == .type2D, target.mipmapLevelCount == 1,
              let scope = frames.scope, scope.width == target.width, scope.height == target.height else { return false }
        let ticket: PreviewFrameCache<MTLTexture>.Ticket?
        if capture {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,
                width:target.width, height:target.height, mipmapped:false)
            desc.storageMode = .private
            let estimate = max(target.width * target.height * 4, device.heapTextureSizeAndAlign(descriptor:desc).size)
            ticket = frames.beginWrite(frame, requiredBytes:estimate) {
                guard let texture = device.makeTexture(descriptor:desc) else { return nil }
                texture.label = "Animuse · preview frame"
                return (texture, texture.allocatedSize)
            }
        } else {
            ticket = frames.beginRead(frame)
        }
        guard let ticket else { return false }
        let id = ticket.id
        guard let blit = command.makeBlitCommandEncoder() else {
            if capture { frames.endWrite(id, success:false) } else { frames.endRead(id, success:false) }
            return false
        }
        if capture { blit.copy(from:target, to:ticket.surface) }
        else { blit.copy(from:ticket.surface, to:target) }
        blit.endEncoding()
        command.addCompletedHandler { buffer in
            let complete = buffer.status == .completed
            DispatchQueue.main.async {
                if capture { frames.endWrite(id, success:complete) }
                else { frames.endRead(id, success:complete) }
            }
        }
        return true
    }

    private var whiteTexture: MTLTexture?
    struct BlendUniforms { var mode: Int32; var count: Int32 }

    // The mode is a fragment uniform, not a compile-time specialization.
    private lazy var blendPipeline: MTLRenderPipelineState? = {
        guard let vf = library?.makeFunction(name: "vertex_skinned"),
              let ff = library?.makeFunction(name: "fragment_blend") else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.label = "BlendAndMask"
        desc.vertexFunction = vf
        desc.fragmentFunction = ff
        desc.vertexDescriptor = vertexDescriptor
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = false
        return try? device.makeRenderPipelineState(descriptor: desc)
    }()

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
    private var backgroundKey: (Gradient, Double, Double)?
    private var backgroundAsset: RenderAsset?

    /// Full-canvas quad textured with the project's background gradient (cached).
    private func backgroundQuad(project: Project) -> RenderAsset? {
        guard let g = project.backgroundGradient else {
            backgroundKey = nil
            backgroundAsset = nil
            return nil
        }
        let key = (g, project.canvasWidth, project.canvasHeight)
        if let last = backgroundKey, last == key, let a = backgroundAsset { return a }
        guard let gradient = VectorRasterizer.gradientImage(g),
              let image = VectorRasterizer.workingImage(gradient) else { return nil }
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
            let asset = RenderAsset(vertexBuffer: vb, indexBuffer: ib, indexCount: indices.count, texture: tex, boneIDs: [], meshBounds: .zero, pixelSize: .zero)
            backgroundKey = key
            backgroundAsset = asset
            return asset
        } catch {
            return nil
        }
    }

    private func encodeBackground(project: Project, transform: ViewTransform, into enc: MTLRenderCommandEncoder) {
        guard let pipeline, let sampler, let bg = backgroundQuad(project: project) else {
            if project.backgroundGradient != nil { incompleteFrame = true }
            return
        }
        enc.setCullMode(.none)
        enc.setFragmentSamplerState(sampler, index: 0)
        var proj = transform.matrix
        var identity = matrix_identity_float4x4
        enc.setRenderPipelineState(pipeline)
        var uniforms = LayerUniforms(layerMatrix: matrix_identity_float4x4, tint: SIMD4<Float>(1, 1, 1, 1))
        enc.setVertexBuffer(bg.vertexBuffer, offset: 0, index: 0)
        enc.setVertexBytes(&proj, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        enc.setVertexBytes(&identity, length: MemoryLayout<simd_float4x4>.stride, index: 2)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<LayerUniforms>.stride, index: 3)
        enc.setFragmentTexture(bg.texture, index: 0)
        enc.drawIndexedPrimitives(type: .triangle, indexCount: bg.indexCount, indexType: .uint32, indexBuffer: bg.indexBuffer, indexBufferOffset: 0)
    }

    /// One private premultiplied texture per active nesting level, reused on
    /// a serial Metal queue. Two size classes keep in-focus and padded depth
    /// passes from reallocating each other's buffers for every sibling.
    private var groupScratch: [Int: MTLTexture] = [:]
    // A composite matte must outlive its group scratch pass. Keep one
    // distinct texture for each source until all consumers in this pose
    // have been encoded. The same serial command queue also reuses them
    // for subsequent preview, onion-skin, eye and export passes.
    private var compositeMaskPool = [MTLTexture]()
    private var compositeMasks = [UUID:MTLTexture]()
    private var matteDefocusPadding: Int?
    private var compositeParticleIDs = Set<UUID>()
    private var particleSurface: MTLTexture?
    private struct MatteScope {
        let root: UUID
        let layers: [UUID:Layer]
    }
    private var groupQuad: (vertex: MTLBuffer, index: MTLBuffer)?
    private func surface(like target: MTLTexture, level: Int, padded: Bool) -> MTLTexture? {
        let slot = level * 2 + (padded ? 1 : 0)
        if let prior = groupScratch[slot], prior.width == target.width, prior.height == target.height {
            return prior
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,
            width:target.width, height:target.height, mipmapped:false)
        d.storageMode = .private
        d.usage = [.shaderRead,.renderTarget]
        groupScratch[slot] = nil
        guard let texture = device.makeTexture(descriptor:d) else { return nil }
        texture.label = "Animuse · isolated group \(level+1)"
        groupScratch[slot] = texture
        return texture
    }

    private func groupAsset(_ texture: MTLTexture) -> RenderAsset? {
        if groupQuad == nil {
            func corner(_ x: Float, _ y: Float) -> Vertex {
                Vertex(position:SIMD2(x,y),uv:SIMD2((x+1)/2,(1-y)/2),
                       color:SIMD4(1,1,1,1),boneIndex:.zero,boneWeight:.zero)
            }
            var vertices = [corner(-1,1),corner(1,1),corner(-1,-1),corner(1,-1)]
            var indices: [UInt32] = [0,2,1, 1,2,3]
            guard let v = device.makeBuffer(bytes:&vertices,length:4*MemoryLayout<Vertex>.stride,options:.storageModeShared),
                  let i = device.makeBuffer(bytes:&indices,length:6*MemoryLayout<UInt32>.stride,options:.storageModeShared)
            else { return nil }
            groupQuad = (v,i)
        }
        guard let quad = groupQuad else { return nil }
        return RenderAsset(vertexBuffer:quad.vertex, indexBuffer:quad.index, indexCount:6, texture:texture,
                           boneIDs:[], meshBounds:.zero, pixelSize:.zero)
    }

    /// Raw stencils placed on a precomposited NDC quad need the inverse
    /// camera/projection; already-screen-space stencils must stay untouched.
    private func screenMasks(_ masks: inout PreparedMasks, for layer:Layer, pose:Pose, view:ViewTransform) {
        for (j,entry) in layer.maskStencils.enumerated() {
            if entry.expandPixel == true || entry.composited == true { continue }
            let pin = pose.depthPlanes?[entry.source]?.pinhole
            if pin?.edgeOn == true { masks.uniforms[j].settings.w = 0; continue }
            let camera = view.matrix
            let projection = pin.map { camera * simd_float4x4(columns:$0.columns) } ?? camera
            masks.uniforms[j].matrix = masks.uniforms[j].matrix * simd_inverse(projection)
        }
    }

    /// Keep ordinary contiguous leaf runs on their existing fast path. A
    /// matte participant's emitter is one logical layer, not N copies of
    /// its layer opacity or mask. Preserve the exact painter position.
    private func drawLeaves(pose:Pose, transform:ViewTransform, range:Range<Int>,
                            into first:MTLRenderCommandEncoder, destination:MTLRenderPassDescriptor,
                            command:MTLCommandBuffer, tint:SIMD4<Float>, isolated:Bool,
                            matte:MatteScope?) -> MTLRenderCommandEncoder? {
        var enc = first, cursor = range.lowerBound
        if !compositeParticleIDs.isEmpty {
            for i in range where compositeParticleIDs.contains(drawOrder[i].id) {
                if cursor < i {
                    encode(pose:pose,transform:transform,into:enc,tint:tint,range:cursor..<i,
                           isolated:isolated,matte:matte)
                }
                cursor = i+1
                let layer = drawOrder[i]
                let effective = drawOpacity(layer,pose:pose,isolated:isolated,matte:matte)
                if effective <= 0.001 { continue }
                guard let next = drawParticleSurface(layer,pose:pose,view:transform,initial:enc,
                                  destination:destination,command:command,alpha:Float(effective),tint:tint) else {
                    return nil
                }
                enc = next
            }
        }
        if cursor < range.upperBound {
            encode(pose:pose,transform:transform,into:enc,tint:tint,range:cursor..<range.upperBound,
                   isolated:isolated,matte:matte)
        }
        return enc
    }

    /// Draw and combine sprite alpha first, then mask/fade the emitter
    /// exactly once. Applying a half-mask to two overlapping opaque stamps
    /// separately gives .75, which is not the correct half-covered emitter.
    private func drawParticleSurface(_ layer:Layer,pose:Pose,view:ViewTransform,initial:MTLRenderCommandEncoder,
                                     destination:MTLRenderPassDescriptor,command:MTLCommandBuffer,
                                     alpha:Float,tint:SIMD4<Float>) -> MTLRenderCommandEncoder? {
        guard soloPlate == nil, pose.depthPlanes == nil, layer.kind == .particle,
              let instances = pose.particleTransforms[layer.id] else {
            initial.endEncoding(); failedComposite = true; return nil
        }
        if !instances.contains(where:{ $0.opacity > 0 }) { return initial }
        guard let attachment = destination.colorAttachments[0], let target = attachment.texture,
              let sampler, let sprite = frameAsset(layer,pose:pose), sprite.boneIDs.isEmpty,
              var masks = prepareMasks(for:layer,pose:pose,view:view) else {
            initial.endEncoding(); failedComposite = true; return nil
        }
        if particleSurface?.width != target.width || particleSurface?.height != target.height {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,
                width:target.width,height:target.height,mipmapped:false)
            d.storageMode = .private
            d.usage = [.shaderRead,.renderTarget]
            particleSurface = device.makeTexture(descriptor:d)
            particleSurface?.label = "Animuse · isolated particle emitter"
        }
        guard let surface = particleSurface, let plate = groupAsset(surface) else {
            initial.endEncoding(); failedComposite = true; return nil
        }
        screenMasks(&masks,for:layer,pose:pose,view:view)
        initial.endEncoding()
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = surface
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red:0,green:0,blue:0,alpha:0)
        pass.colorAttachments[0].storeAction = .store
        guard let emit = command.makeRenderCommandEncoder(descriptor:pass) else {
            failedComposite = true; return nil
        }
        emit.label = "Particle emitter · transparent instances"
        emit.setCullMode(.none); emit.setFragmentSamplerState(sampler,index:0)
        let base = (pose.layerTransform[layer.id] ?? .identity).simd4
        var camera = view.matrix
        var identity = matrix_identity_float4x4
        var palette = [identity]
        let unmasked = PreparedMasks()
        for instance in instances where instance.opacity > 0 {
            var u = LayerUniforms(layerMatrix:base*instance.transform.simd4,
                                  tint:SIMD4(1,1,1,Float(instance.opacity)))
            drawAsset(sprite,mode:.normal,proj:&camera,palette:&palette,uniforms:&u,masks:unmasked,into:emit)
        }
        emit.endEncoding()
        attachment.loadAction = .load
        guard let resume = command.makeRenderCommandEncoder(descriptor:destination) else {
            failedComposite = true; return nil
        }
        resume.setCullMode(.none); resume.setFragmentSamplerState(sampler,index:0)
        var u = LayerUniforms(layerMatrix:identity,tint:SIMD4(tint.x,tint.y,tint.z,alpha*tint.w))
        drawAsset(plate,mode:layer.blendMode ?? .normal,proj:&identity,palette:&palette,uniforms:&u,masks:masks,into:resume)
        return resume
    }

    /// Takes ownership of its input encoder; on success the returned encoder
    /// is active on the same attachment. Failure always ends the active pass.
    private func drawStack(pose: Pose, transform: ViewTransform, range: Range<Int>,
                           into first: MTLRenderCommandEncoder, destination: MTLRenderPassDescriptor,
                           command: MTLCommandBuffer, spans: [GroupCompositeEdit.Span], level: Int = 0,
                           tint: SIMD4<Float> = SIMD4(1,1,1,1), layout:DepthPlanes.Stack? = nil,
                           defocus:Bool = true, matte:MatteScope? = nil) -> MTLRenderCommandEncoder? {
        var enc = first
        var cursor = range.lowerBound
        for (index,item) in spans.enumerated() where item.level == level && range.contains(item.range.lowerBound) {
            if cursor < item.range.lowerBound {
                guard let leaves = drawLeaves(pose:pose,transform:transform,range:cursor..<item.range.lowerBound,
                    into:enc,destination:destination,command:command,tint:tint,isolated:level>0,matte:matte) else { return nil }
                enc = leaves
            }
            guard item.range.upperBound <= range.upperBound, level < GroupCompositeEdit.maxDepth else {
                enc.endEncoding(); failedComposite = true; return nil
            }
            cursor = item.range.upperBound
            let folder = item.layer
            // PSD stores isolated-group opacity and blend on its folder,
            // not once per child (overlaps would otherwise darken).
            let local = matte.map { pose.compositeMatteOpacity(folder,within:$0.root,resolvedLayers:$0.layers) }
                ?? pose.compositeOpacity(folder)
            let alpha = (soloPlate == nil ? Float(local) : 1) * tint.w
            let mixed = layout?.mixed.contains(index) == true
            if alpha <= 0.001 || (!mixed && pose.depthPlanes?[folder.id]?.pinhole?.edgeOn == true) { continue }
            enc.endEncoding()
            guard let attachment = destination.colorAttachments[0], let target = attachment.texture,
                  let texture = surface(like:target,level:level,padded:target.storageMode == .private),
                  let asset = groupAsset(texture), let sampler,
                  var masks = prepareMasks(for:folder,pose:pose,view:transform) else {
                failedComposite = true; return nil
            }
            screenMasks(&masks,for:folder,pose:pose,view:transform)
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red:0,green:0,blue:0,alpha:0)
            pass.colorAttachments[0].storeAction = .store
            guard let child = command.makeRenderCommandEncoder(descriptor:pass) else {
                failedComposite = true; return nil
            }
            child.label = "Isolated group · transparent children"
            let filled: MTLRenderCommandEncoder?
            if mixed, let layout, let depth = pose.depthPlanes {
                filled = drawScope(depth:depth,layout:layout,parent:index,pose:pose,transform:transform,into:child,
                                   destination:pass,command:command,spans:spans,level:level+1,defocus:defocus,matte:matte)
            } else {
                filled = drawStack(pose:pose,transform:transform,range:item.range,into:child,
                                   destination:pass,command:command,spans:spans,level:level+1,layout:layout,defocus:defocus,matte:matte)
            }
            guard let filled else { return nil }
            filled.endEncoding()
            attachment.loadAction = .load
            guard let next = command.makeRenderCommandEncoder(descriptor:destination) else {
                failedComposite = true; return nil
            }
            enc = next
            enc.setCullMode(.none)
            enc.setFragmentSamplerState(sampler,index:0)
            var identity = matrix_identity_float4x4
            var palette = [identity]
            var uniforms = LayerUniforms(layerMatrix:identity, tint:SIMD4(tint.x,tint.y,tint.z,alpha))
            // The root matte is composited over transparent, not its parent's
            // background. Within the matte, descendants retain their modes.
            let mode: BlendMode = soloPlate == nil && matte?.root != folder.id ? (folder.blendMode ?? .normal) : .normal
            drawAsset(asset,mode:mode,proj:&identity,palette:&palette,
                      uniforms:&uniforms,masks:masks,into:enc)
        }
        if cursor < range.upperBound {
            return drawLeaves(pose:pose,transform:transform,range:cursor..<range.upperBound,
                              into:enc,destination:destination,command:command,tint:tint,isolated:level>0,matte:matte)
        }
        return enc
    }

    private func resetFrame() {
        failedPointFrame = false
        failedComposite = false
        incompleteFrame = false
        if setupError?.hasPrefix("合成") == true { setupError = nil }
        if setupError?.hasPrefix("节点动画") == true { setupError = nil }
        if setupError?.hasPrefix("多平面景深") == true { setupError = nil }
    }

    /// Keep the camera's depth sort local to each isolated folder.
    /// A mixed folder is never blurred wholesale, even when its *anchor*
    /// is out of focus. This is what prevents a second blur on the children.
    private func drawScope(depth:DepthPlanes,layout:DepthPlanes.Stack,parent:Int?,pose:Pose,transform:ViewTransform,
                           into initial:MTLRenderCommandEncoder,destination:MTLRenderPassDescriptor,
                           command:MTLCommandBuffer,spans:[GroupCompositeEdit.Span],level:Int,
                           tint:SIMD4<Float> = SIMD4(1,1,1,1),defocus:Bool = true,
                           matte:MatteScope? = nil) -> MTLRenderCommandEncoder? {
        var canvas = initial
        for part in layout.ordered(in:depth,parent:parent) {
            if let matte {
                // The visible scene eye/opacity does not decide whether a
                // hidden matte root's sheet belongs in its own source pass.
                guard drawOrder[part.range].contains(where:{
                    pose.compositeMatteOpacity($0,within:matte.root,resolvedLayers:matte.layers) > 0.001
                }) else { continue }
            } else {
                guard drawOrder[part.range].contains(where:pose.isVisible) else { continue }
            }
            let band = depth.band(part,pixelScale:transform.scale)
            if defocus && band.sigma > 0 {
                if depthCompositor == nil, let library {
                    depthCompositor = MultiplaneCompositor(device:device,library:library)
                }
                guard let compositor = depthCompositor else {
                    canvas.endEncoding()
                    setupError = "多平面景深不可用，请检查 Metal 或把光圈设为 0"
                    return nil
                }
                let result = compositor.composite([band],into:canvas,destination:destination,
                                                  command:command,transform:transform,
                                                  fixedPadding:matteDefocusPadding) { range, view, encoder, pass in
                    self.drawStack(pose:pose,transform:view,range:range,into:encoder,destination:pass,
                                   command:command,spans:spans,level:level,tint:tint,matte:matte)
                }
                guard let result else {
                    setupError = "多平面景深渲染失败，请降低画面分辨率或检查组蒙版。"
                    return nil
                }
                canvas = result
            } else {
                guard let next = drawStack(pose:pose,transform:transform,range:part.range,into:canvas,
                                           destination:destination,command:command,spans:spans,level:level,
                                           tint:tint,layout:layout,defocus:defocus,matte:matte) else { return nil }
                canvas = next
            }
        }
        return canvas
    }

    /// Complete every referenced isolated source over transparency in
    /// dependency order. A source can be used more than once, but never
    /// samples its own destination, its parent backdrop or an earlier pose.
    /// This consumes the initial encoder on failure like drawStack.
    private func prepareCompositeMasks(pose:Pose, transform:ViewTransform,
                                       initial:MTLRenderCommandEncoder, destination:MTLRenderPassDescriptor,
                                       command:MTLCommandBuffer, spans:[GroupCompositeEdit.Span],
                                       layout:DepthPlanes.Stack?, defocus:Bool = true) -> MTLRenderCommandEncoder? {
        compositeMasks.removeAll(keepingCapacity:true)
        matteDefocusPadding = nil
        compositeParticleIDs.removeAll(keepingCapacity:true)
        let plan: CompositeMaskGraph.Plan
        do {
            plan = try CompositeMaskGraph.plan(pose.project)
        } catch {
            initial.endEncoding()
            setupError = "合成蒙版：\(error.localizedDescription)"
            return nil
        }
        if plan.order.isEmpty {
            compositeMaskPool.removeAll(keepingCapacity:true)
            particleSurface = nil
            return initial
        }
        compositeParticleIDs = plan.particleLayers
        if compositeParticleIDs.isEmpty { particleSurface = nil }
        // Draw every detached matte sharply in the same (possibly
        // enlarged) viewport as the receiving sheet. No aperture ray,
        // cropped source, or another eye can substitute for this view.
        if plan.usesProjectedMattes {
            do {
                guard let depth = pose.depthPlanes, let layout else { throw CompositeMaskGraph.Problem.depth }
                let margin = try plan.projectedMargin(depth:depth,layout:layout,
                    eye:pose.project.camera.multiplane?.stereo,pixelScale:transform.scale,
                    canvasPixelScale:transform.scale/max(0.01,pose.camera.zoom),defocus:defocus)
                if margin > 0 { matteDefocusPadding = margin }
            } catch {
                initial.endEncoding()
                setupError = "合成蒙版：" + error.localizedDescription
                return nil
            }
        }
        guard soloPlate == nil, plan.usesProjectedMattes == (layout != nil),
              let attachment = destination.colorAttachments[0], let target = attachment.texture else {
            initial.endEncoding()
            setupError = "合成蒙版：暂不能分层读取，或镜头投影不可用。"
            return nil
        }
        let margin = matteDefocusPadding ?? 0
        let width = target.width+2*margin, height = target.height+2*margin
        do {
            try plan.checkSurface(width:target.width,height:target.height,margin:margin)
        } catch {
            initial.endEncoding()
            setupError = "合成蒙版：" + error.localizedDescription
            return nil
        }
        if compositeMaskPool.count != plan.order.count ||
            compositeMaskPool.first?.width != width || compositeMaskPool.first?.height != height {
            compositeMaskPool.removeAll(keepingCapacity:true)
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,
                width:width,height:height,mipmapped:false)
            desc.storageMode = .private
            desc.usage = [.renderTarget,.shaderRead]
            for i in plan.order.indices {
                guard let texture = device.makeTexture(descriptor:desc) else {
                    compositeMaskPool.removeAll(keepingCapacity:true)
                    initial.endEncoding()
                    setupError = "合成蒙版表面无法在当前设备分配。请降低分辨率。"
                    return nil
                }
                texture.label = "Animuse · resolved matte \(i+1)"
                compositeMaskPool.append(texture)
            }
        }
        let indices = Dictionary(uniqueKeysWithValues:spans.map { ($0.layer.id,$0) })
        var atlasView = transform
        atlasView.width = Double(width); atlasView.height = Double(height)
        initial.endEncoding()
        for (i,id) in plan.order.enumerated() {
            guard let span = indices[id] else {
                setupError = "合成蒙版来源不再包含可渲染子层。"
                return nil
            }
            let texture = compositeMaskPool[i]
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red:0,green:0,blue:0,alpha:0)
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = command.makeRenderCommandEncoder(descriptor:pass),
                  let filled = drawStack(pose:pose,transform:atlasView,range:span.range,into:encoder,
                      destination:pass,command:command,spans:spans,level:span.level,layout:layout,defocus:false,
                      matte:MatteScope(root:id,layers:plan.layers)) else { return nil }
            filled.endEncoding()
            guard !failedComposite, !failedPointFrame else { return nil }
            compositeMasks[id] = texture
        }
        attachment.loadAction = .load
        return command.makeRenderCommandEncoder(descriptor:destination)
    }

    /// Native preview and original-resolution exports share pass boundaries.
    private func finishFrame(pose: Pose, transform: ViewTransform, initial: MTLRenderCommandEncoder,
                             destination: MTLRenderPassDescriptor, command: MTLCommandBuffer) -> Bool {
        guard let spans = try? GroupCompositeEdit.spans(pose.project, order:drawOrder) else {
            initial.endEncoding()
            setupError = "合成组层级无效或图层顺序被拆开。"
            return false
        }
        if spans.isEmpty { groupScratch.removeAll(keepingCapacity:true) }
        let layout = pose.depthPlanes.map { DepthPlanes.Stack(depth:$0,order:drawOrder,spans:spans) }
        guard let canvas = prepareCompositeMasks(pose:pose,transform:transform,initial:initial,
                             destination:destination,command:command,spans:spans,layout:layout) else {
            if setupError == nil { setupError = "合成蒙版无法生成完整的来源表面。" }
            return false
        }
        let result: MTLRenderCommandEncoder?
        if let depth = pose.depthPlanes, let layout {
            result = drawScope(depth:depth,layout:layout,parent:nil,pose:pose,transform:transform,into:canvas,
                              destination:destination,command:command,spans:spans,level:0)
        } else {
            depthCompositor = nil
            result = drawStack(pose:pose,transform:transform,range:drawOrder.indices,into:canvas,
                               destination:destination,command:command,spans:spans)
        }
        guard let result else {
            if setupError == nil { setupError = "合成组渲染失败，请检查蒙版、层级或画面尺寸。" }
            return false
        }
        result.endEncoding()
        return true
    }

    // Each item is 128 bytes, matching StencilUniforms in Shaders.metal.
    private struct StencilUniforms {
        var matrix: simd_float4x4
        var rect: SIMD4<Float>
        var settings: SIMD4<Float>
        var pixelAxes: SIMD4<Float> = .zero
        var screenSample: SIMD4<Float> = .zero
    }
    private struct PreparedMasks {
        var uniforms = [StencilUniforms]()
        var textures = [MTLTexture]()
    }

    private func prepareMasks(for layer: Layer, pose: Pose, view: ViewTransform) -> PreparedMasks? {
        var result = PreparedMasks()
        guard layer.maskLayerID != nil else { return result }
        let entries = layer.maskStencils
        guard entries.count <= MaskStencil.limit else { return nil }
        for entry in entries {
            let id = entry.source
            if entry.composited == true {
                guard let texture = compositeMasks[id], entry.excludeStrokes != true,
                      let offset = DepthOverscan.offset(atlasWidth:texture.width,atlasHeight:texture.height,
                          viewWidth:view.width,viewHeight:view.height) else { return nil }
                var axes = SIMD4<Float>.zero
                if entry.expandPixel == true {
                    let step = view.scale / max(0.01,pose.camera.zoom)
                    let x = Float(step*cos(view.rotation)), y = Float(step*sin(view.rotation))
                    axes = SIMD4(x,y,-y,x)
                }
                let item = StencilUniforms(matrix:matrix_identity_float4x4,
                    rect:SIMD4(-Float(offset.x),-Float(offset.y),Float(texture.width),Float(texture.height)),
                    settings:SIMD4(entry.shaderOperation,entry.inverted ? 1 : 0,Float(entry.opacity),1),
                    pixelAxes:axes,screenSample:SIMD4(1,0,0,0))
                result.uniforms.append(item)
                result.textures.append(texture)
                continue
            }
            guard let source = pose.layerAt(id), source.isRenderable else { return nil }
            // Vector stencils need the *deformed* shape. Sampling an
            // undeformed texture quad here would lose the skeletal mesh.
            var m = pose.layerTransform[id] ?? .identity
            let asset: RenderAsset?
            if entry.excludeStrokes == true || (source.kind == .vector && !source.boundBoneIDs.isEmpty) {
                asset = cache.pointAsset(layer:source,pose:pose,device:device,loader:textureLoader,
                                         excludingStrokes:entry.excludeStrokes == true)
            } else {
                if source.kind == .text && source.hasCurvers { return nil }
                if source.kind == .image && (source.samplesTextureMesh) { return nil }
                if let bone = source.boundBoneIDs.first { m = m * pose.skinMatrix(forBone:bone) * (source.rigidBindOffset ?? .identity) }
                asset = frameAsset(source,pose:pose)
            }
            guard let mask = asset, !mask.meshBounds.isEmpty else { return nil }
            var alpha = pose.stencilOpacity[id] ?? 1
            if abs(m.a*m.d - m.b*m.c) < 1e-12 { alpha = 0 }
            var inverse = m.inverted.simd4
            var axes = SIMD4<Float>.zero
            if entry.expandPixel == true {
                // The neighbouring samples belong to the final canvas, not
                // the source image. Undo the editor viewport, then the source
                // plane's projective lens, for *each* offset. A local UV step
                // would expand a scaled sprite by the wrong number of pixels.
                let pin = pose.depthPlanes?[id]?.pinhole
                if pin?.edgeOn == true { alpha = 0 }
                else {
                    let projection = pin.map { view.matrix * simd_float4x4(columns:$0.columns) } ?? view.matrix
                    let ndc = AffineTransform(a:2/view.width,b:0,c:0,d:-2/view.height,tx:-1,ty:1)
                    inverse = inverse * simd_inverse(projection) * ndc.simd4
                    let step = view.scale / max(0.01,pose.camera.zoom)
                    let x = Float(step*cos(view.rotation)), y = Float(step*sin(view.rotation))
                    axes = SIMD4(x,y,-y,x)
                }
            } else if layer.isolatedGroup != true, let optical = pose.depthPlanes?[layer.id]?.pinhole,
               let plane = pose.depthPlanes?[id]?.pinhole {
                if let ray = optical.onto(plane) { inverse = (m.inverted * ray).simd4 }
                else { alpha = 0 }
            }
            let b = mask.meshBounds
            let op = entry.shaderOperation
            // The private pupil PNG is sampled as a transparent finite
            // plate, not a sprite with an infinitely repeated edge texel.
            let finitePlate = entry.expandPixel == true && source.kind == .image && !source.visible &&
                !pose.project.isPerspectiveCamera && CompositeMaskGraph.usesSampledPupil(pose.project)
            let item = StencilUniforms(matrix:inverse,
                rect:SIMD4(Float(b.minX),Float(b.minY),Float(b.width),Float(b.height)),
                settings:SIMD4(op,entry.inverted ? 1 : 0,Float(entry.opacity),Float(alpha)),
                pixelAxes:axes,screenSample:SIMD4(0,finitePlate ? 1 : 0,0,0))
            result.uniforms.append(item)
            result.textures.append(mask.texture)
        }
        return result
    }

    private func drawOpacity(_ layer:Layer, pose:Pose, isolated:Bool, matte:MatteScope?) -> Double {
        matte.map { pose.compositeMatteOpacity(layer,within:$0.root,resolvedLayers:$0.layers) }
            ?? (isolated ? pose.compositeOpacity(layer) : pose.effectiveOpacity(layer))
    }

    private func encode(pose: Pose, transform: ViewTransform, into enc: MTLRenderCommandEncoder,
                        tint: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1), range: Range<Int>? = nil,
                        isolated: Bool = false, matte: MatteScope? = nil) {
        guard pipeline != nil, let sampler else { return }
        enc.setCullMode(.none)
        enc.setFragmentSamplerState(sampler, index: 0)
        let viewMatrix = transform.matrix
        var proj = viewMatrix
        for i in range ?? drawOrder.indices {
            let layer = drawOrder[i]
            // An unexpected alternate leaf path should fail closed rather
            // than re-introduce the per-stamp mask math for an emitter.
            if compositeParticleIDs.contains(layer.id) { failedComposite = true; continue }
            if let soloPlate, soloPlate != layer.id { continue }
            // drawOrder is already renderable-only. Match Pose.isVisible's threshold
            // without walking the parent/switch chain twice for each visible layer.
            let effective = drawOpacity(layer,pose:pose,isolated:isolated,matte:matte)
            guard effective > 0.001 else { continue }
            let optical = pose.depthPlanes?[layer.id]?.pinhole
            if optical?.edgeOn == true || pose.isBlankRenderDrawing(layer) { continue }
            if layer.kind == .particle, let instances = pose.particleTransforms[layer.id],
               !instances.contains(where:{ $0.opacity > 0 }) { continue }
            guard let asset = frameAsset(layer, pose: pose) else {
                // Unready or missing source assets must not convert a
                // partially rendered alpha surface into visible artwork.
                incompleteFrame = true
                if soloPlate != nil || matte != nil { failedComposite = true }
                continue
            }
            // Preserve W until Metal clips each triangle and does perspective-
            // correct interpolation, including the animated mesh's UV and mask.
            proj = optical.map { viewMatrix * simd_float4x4(columns: $0.columns) } ?? viewMatrix
            let opacity = Float(min(1, effective)) * tint.w
            let base = (pose.layerTransform[layer.id] ?? .identity).simd4
            var palette = asset.boneIDs.enumerated().map { index, id in
                let skin = pose.skinMatrix(forBone:id)
                return (layer.bindInverse(slot:index).map { skin * $0 } ?? skin).simd4
            }
            while palette.count < 4 { palette.append(matrix_identity_float4x4) }
            // Do not flash unmasked art when a texture is still being built.
            guard let masks = prepareMasks(for:layer,pose:pose,view:transform) else { failedComposite = true; continue }
            let mode: BlendMode = soloPlate == nil ? (layer.blendMode ?? .normal) : .normal
            if layer.kind == .particle, let instances = pose.particleTransforms[layer.id] {
                for inst in instances where inst.opacity > 0 {
                    var uniforms = LayerUniforms(layerMatrix: base * inst.transform.simd4, tint: SIMD4<Float>(tint.x, tint.y, tint.z, opacity * Float(inst.opacity)))
                    drawAsset(asset, mode: mode, proj: &proj, palette: &palette, uniforms: &uniforms, masks: masks, into: enc)
                }
                continue
            }
            var uniforms = LayerUniforms(layerMatrix: base, tint: SIMD4<Float>(tint.x, tint.y, tint.z, opacity))
            drawAsset(asset, mode: mode, proj: &proj, palette: &palette, uniforms: &uniforms, masks: masks, into: enc)
        }
    }

    private func drawAsset(_ asset: RenderAsset, mode: BlendMode, proj: inout simd_float4x4, palette: inout [simd_float4x4], uniforms: inout LayerUniforms, masks: PreparedMasks, into enc: MTLRenderCommandEncoder) {
        // The normal fast path does not sample a mask; masked normal layers use mode 0.
        let needsBlend = mode != .normal || !masks.uniforms.isEmpty
        // Never silently fall back to opaque normal compositing.
        guard let state = needsBlend ? blendPipeline : pipeline else { failedComposite = true; return }
        enc.setRenderPipelineState(state)
        enc.setVertexBuffer(asset.vertexBuffer, offset: 0, index: 0)
        enc.setVertexBytes(&proj, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        enc.setVertexBytes(&palette, length: MemoryLayout<simd_float4x4>.stride * palette.count, index: 2)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<LayerUniforms>.stride, index: 3)
        enc.setFragmentTexture(asset.texture, index: 0)
        if needsBlend {
            guard let white = placeholderTexture() else { failedComposite = true; return }
            var blend = BlendUniforms(mode:Int32(modeIndex(mode)), count:Int32(masks.uniforms.count))
            enc.setFragmentBytes(&blend, length:MemoryLayout<BlendUniforms>.stride, index:0)
            // Metal validates every bound slot even when a shader branch skips it.
            for i in 0..<MaskStencil.limit {
                enc.setFragmentTexture(i < masks.textures.count ? masks.textures[i] : white, index:i+1)
            }
            var rows = masks.uniforms
            if rows.isEmpty { rows.append(StencilUniforms(matrix:matrix_identity_float4x4, rect:.zero, settings:.zero)) }
            rows.withUnsafeBufferPointer { buffer in
                if let first = buffer.baseAddress {
                    enc.setFragmentBytes(first, length:buffer.count * MemoryLayout<StencilUniforms>.stride, index:1)
                }
            }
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
        case .overlay: return 6
        case .hardLight: return 7
        case .softLight: return 8
        case .colorDodge: return 9
        case .colorBurn: return 10
        case .difference: return 11
        case .exclusion: return 12
        case .hue: return 13
        case .saturation: return 14
        case .color: return 15
        case .luminosity: return 16
        }
    }

    /// Use one renderer-local readback allocation. During playback
    /// evaluate the centre exposure. A paused frame takes the same
    /// shutter and pupil path as the production preview.
    func reviewFrame(project:Project,time:Double,width:Int,height:Int,moving:Bool) -> [UInt8]? {
        if moving,!CompositeMaskGraph.usesSampledPupil(project) {
            return sampleBGRA(project:project,time:time,width:width,height:height)
        }
        return renderBGRA(project:project,time:time,width:width,height:height)
    }

    /// Serial export readback owns its scratch texture. Only copied bytes escape, so the
    /// next frame can reuse the allocation without mutating an earlier caller's texture.
    func renderBGRA(project: Project, time: Double, width: Int, height: Int) -> [UInt8]? {
        do {
            if CompositeMaskGraph.usesSampledPupil(project) {
                return try ProjectedPupil.renderTemporal(project,time:time,width:width,height:height,
                                                         sample:renderPupilRay)
            }
            if project.camera.exposure == nil {
                return sampleBGRA(project: project, time: time, width: width, height: height)
            }
            return try FilmExposureRenderer.render(project: project, time: time, width: width, height: height) { p, t, w, h in
                try autoreleasepool {
                    guard let pixels = self.sampleBGRA(project: p, time: t, width: w, height: h) else {
                        throw FilmExposure.Problem.frame
                    }
                    return pixels
                }
            }
        } catch let problem as ProjectedPupil.Problem {
            setupError = "合成蒙版：" + problem.localizedDescription
            return nil
        } catch let problem as CompositeMaskGraph.Problem {
            setupError = "合成蒙版：" + problem.localizedDescription
            return nil
        } catch let limit as CompositeMaskGraph.Plan.SurfaceLimit {
            setupError = "合成蒙版：" + limit.localizedDescription
            return nil
        } catch { return nil }
    }

    func renderStereoBGRA(project: Project, time: Double, width: Int, height: Int) throws -> [UInt8] {
        if CompositeMaskGraph.usesSampledPupil(project) {
            return try ProjectedPupil.renderTemporal(project,time:time,width:width,height:height,
                                                     sample:renderPupilRay)
        }
        return try StereoMeshFrame.render(project:project,time:time,width:width,height:height) { p,t,w,h,meshes in
            try autoreleasepool {
                let (pass,ids) = try meshes?.installing { plate in
                    try SequencePNG.encodeStraight(plate.rgba,width:plate.side,height:plate.side,color:.linearSRGB)
                } ?? (p,[])
                guard let pixels = self.sampleBGRA(project:pass,time:t,width:w,height:h,meshTextures:ids) else {
                    throw ExportError.renderFailed
                }
                return pixels
            }
        }
    }

    private func verifyPupilPlates(_ p:Project) throws {
        for id in CompositeMaskGraph.pupilAlphaPlateIDs(in:p) {
            guard let row = p.layer(id), let asset = p.assets.first(where:{ $0.id == row.assetID })
            else { throw MaskStackEdit.Problem.png }
            if let check = checkedPupilPlates[id], check.bytes == asset.pngBase64 {
                guard check.valid else { throw MaskStackEdit.Problem.png }
                continue
            }
            let settings:[CFString:Any] = [kCGImageSourceShouldCacheImmediately:true]
            let valid = Data(base64Encoded:asset.pngBase64).flatMap { CGImageSourceCreateWithData($0 as CFData,nil) }
                .map { source -> Bool in
                    guard CGImageSourceGetCount(source) == 1,
                          let image = CGImageSourceCreateImageAtIndex(source,0,settings as CFDictionary),
                          CGImageSourceGetStatus(source) == .statusComplete,
                          CGImageSourceGetStatusAtIndex(source,0) == .statusComplete,
                          Double(image.width) == row.bounds.width, Double(image.height) == row.bounds.height
                    else { return false }
                    return true
                } ?? false
            checkedPupilPlates[id] = (asset.pngBase64,valid)
            guard valid else { throw MaskStackEdit.Problem.png }
        }
    }

    /// Raw eye and pupil only. The calling integrator owns shutter, pupil
    /// quadrature, grading grain and the surrounding delivery transaction.
    func renderPupilRay(_ project:Project,_ time:Double,_ width:Int,_ height:Int,_ tap:Vec2) throws -> [UInt8] {
        try autoreleasepool {
            try verifyPupilPlates(project)
            guard project.camera.exposure?.active != true,
                  let pixels = self.sampleBGRA(project:project,time:time,width:width,height:height,pupil:tap)
            else { throw ExportError.renderFailed }
            return pixels
        }
    }

    /// One synchronous readback. A nil ID yields the actual merged view, not
    /// a recomposite of the individual cropped leaves.
    func readPSDPlate(project: Project, time: Double, width: Int, height: Int, layer: UUID?) -> [UInt8]? {
        soloPlate = layer
        defer { soloPlate = nil }
        return sampleBGRA(project: project, time: time, width: width, height: height)
    }

    private func sampleBGRA(project: Project, time: Double, width: Int, height: Int,
                            meshTextures: Set<UUID> = [], pupil:Vec2? = nil) -> [UInt8]? {
        if readbackTexture?.width != width || readbackTexture?.height != height { readbackTexture = nil }
        guard let texture = renderOffscreen(project: project, time: time, width: width, height: height,
                                            reusing: readbackTexture,meshTextures:meshTextures,pupil:pupil) else { return nil }
        readbackTexture = texture
        return Self.readBytes(from: texture)
    }

    /// GIF/APNG/WebP callers expect RGBA8 premultiplied; PNG/video readback stays BGRA.
    func renderPixels(project: Project, time: Double, width: Int, height: Int) -> [UInt8]? {
        guard var out = renderBGRA(project: project, time: time, width: width, height: height) else { return nil }
        PixelChannels.bgraToRGBA(&out)
        return out
    }

    /// Builds GPU assets for the project off the main thread so the first frame after a big change does not stall.
    @MainActor func prewarm(project: Project) {
        cache.prewarm(project: project, device: device, loader: textureLoader)
    }

    /// Ghost frames before/after the playhead (Moho onion skin), tinted red (past) / green-blue (future).
    @MainActor private func encodeOnion(scene project: Project, transform: ViewTransform, time t: Double,
                                        into enc: MTLRenderCommandEncoder, destination:MTLRenderPassDescriptor,
                                        command:MTLCommandBuffer) -> MTLRenderCommandEncoder? {
        guard let spans = try? GroupCompositeEdit.spans(project,order:drawOrder) else {
            enc.endEncoding(); return nil
        }
        var active = enc
        let settings = viewModel?.traceSettings ?? TraceSettings()
        let strength = viewModel?.onionOpacity ?? 0.3
        let samples = settings.samples(in: project, at: t, count: viewModel?.onionFrames ?? 2,
                                       boneID: viewModel?.selection.boneID, layerID: viewModel?.selection.layerID)
        for sample in samples {
            let tint=TraceAppearance.tint(project.traceAppearance,side:sample.past ? .past:.future,
                                          defaultOpacity:strength,distance:sample.distance)
            if tint.w<=0 {continue}
            let pose = Pose(project: project, time: sample.time)
            let placement = sample.past ? settings.past : settings.future
            let v = placement.applied(center: transform.center, scale: transform.scale, rotation: transform.rotation)
            var ghost = transform
            ghost.center = v.center; ghost.scale = v.scale; ghost.rotation = v.rotation
            let layout = pose.depthPlanes.map { DepthPlanes.Stack(depth:$0,order:drawOrder,spans:spans) }
            guard let canvas = prepareCompositeMasks(pose:pose,transform:ghost,initial:active,
                                  destination:destination,command:command,spans:spans,layout:layout,defocus:false) else { return nil }
            let next: MTLRenderCommandEncoder?
            if let depth = pose.depthPlanes, let layout {
                next = drawScope(depth:depth,layout:layout,parent:nil,pose:pose,transform:ghost,into:canvas,
                                 destination:destination,command:command,spans:spans,level:0,tint:tint,defocus:false)
            } else {
                next = drawStack(pose:pose,transform:ghost,range:drawOrder.indices,into:canvas,
                                 destination:destination,command:command,spans:spans,tint:tint)
            }
            guard let next else { return nil }
            active = next
        }
        return active
    }

    // MARK: Offscreen (export)

    /// Builds resident GPU assets. Cinema exports can prepare the set for each
    /// shot at the cut, rather than keeping every scene's large plates resident.
    func prepare(project: Project, streamingShotAssets: Bool = false) {
        checkedPupilPlates.removeAll()
        cache.invalidate()
        stereoMeshTextures.removeAll()
        drawOrder = project.renderOrder
        shotTextureWindow = streamingShotAssets ? ShotTextureWindow(project: project) : nil
        shotTextureIDs = shotTextureWindow?.pinned
        cache.update(project: project, revision: 1, device: device, loader: textureLoader,
                     synchronous: true, assetIDs: shotTextureIDs)
    }

    func renderOffscreen(project: Project, time: Double, width: Int, height: Int) -> MTLTexture? {
        renderOffscreen(project: project, time: time, width: width, height: height, reusing: nil)
    }

    private func renderOffscreen(project: Project, time: Double, width: Int, height: Int, reusing target: MTLTexture?,
                                 meshTextures: Set<UUID> = [], pupil:Vec2? = nil) -> MTLTexture? {
        guard width > 0, height > 0, project.canvasWidth > 0, project.canvasHeight > 0,
              pipeline != nil, sampler != nil else { return nil }
        if cache.lastRevision < 0 { prepare(project: project) }
        let pose:Pose
        do {
            pose = try pupil.map { try Pose.projectedPupil(project:project,time:time,tap:$0) } ??
                Pose(project:project,time:time)
        } catch {
            setupError = "合成蒙版：" + error.localizedDescription
            return nil
        }
        if let window = shotTextureWindow {
            let active = window.active(in: pose)
            let expected = window.pinned.union(active.map(\.id))
            if expected != shotTextureIDs {
                cache.update(project: project, revision: 1, device: device, loader: textureLoader,
                             synchronous: true, boneRest: pose.boneRest, assetIDs: expected)
                shotTextureIDs = expected
            }
            // A missing shot background should fail this export, not silently render a bare frame.
            guard active.allSatisfy({ !$0.tags.contains("backdrop") || cache.asset(for: $0.id) != nil }) else { return nil }
        }
        let updates = stereoMeshTextures.union(meshTextures)
        if !updates.isEmpty {
            // Preserve the regular shot window and its retained assets. A
            // different eye may need a new texture even at the same layer ID.
            let resident = shotTextureIDs.map { updates.intersection($0) } ?? updates
            cache.refreshStereoTextures(for:resident,in:project,boneRest:pose.boneRest,device:device,loader:textureLoader)
            stereoMeshTextures = meshTextures
            guard meshTextures.allSatisfy({ cache.asset(for:$0) != nil }) else { return nil }
        }
        let tex: MTLTexture
        if let target {
            tex = target
        } else {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                              height: height, mipmapped: false)
            desc.usage = [.renderTarget, .shaderRead]
            desc.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: desc) else { return nil }
            tex = texture
        }
        guard let cmd = commandQueue.makeCommandBuffer() else { return nil }
        let rpd = MTLRenderPassDescriptor()
        let bg = project.transparentBackground ? HexColor.RGBA(r: 0, g: 0, b: 0, a: 0) : HexColor.parse(project.backgroundHex)
        guard let ca = rpd.colorAttachments[0] else { return nil }
        ca.texture = tex
        ca.loadAction = .clear
        ca.storeAction = .store
        ca.clearColor = MTLClearColor(red: bg.r, green: bg.g, blue: bg.b, alpha: bg.a)
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return nil }
        resetFrame()
        // Bake project camera animation, never the editor's transient pan/zoom or 90% fit margin.
        let transform = ViewTransform(scale: max(0.01, Double(width) / project.canvasWidth * pose.camera.zoom),
                                      center: pose.camera.center, width: Double(width), height: Double(height))
        encodeBackground(project: project, transform: transform, into: enc)
        guard finishFrame(pose: pose, transform: transform, initial: enc,
                          destination: rpd, command: cmd) else { return nil }
        // Canvas draws may present a placeholder while an asynchronous
        // texture loads. Readback is synchronous: the same omission here is
        // a failed frame, never a successful movie, clipboard or paint input.
        guard !failedPointFrame, !failedComposite, !incompleteFrame else { return nil }
        cmd.commit()
        cmd.waitUntilCompleted()
        guard cmd.status == .completed else { return nil }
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
