import Foundation
import Metal
import MetalPerformanceShaders

/// A two-texture scratch pair, reused in submission order on the renderer's serial
/// command queue. No per-sprite blur or readback. Only an out-of-focus *plane* is
/// isolated; the foreground never appears in the background's blur input.
final class MultiplaneCompositor {
    private let device: MTLDevice
    private let pipeline: MTLRenderPipelineState
    private let irisPipeline: MTLComputePipelineState?
    private var source: MTLTexture?
    private var blurred: MTLTexture?
    private var padding = 0
    private var kernels: [Float: MPSImageGaussianBlur] = [:]

    init?(device: MTLDevice, library: MTLLibrary) {
        guard MPSSupportsMTLDevice(device),
              let vertex = library.makeFunction(name: "vertex_depth_plane"),
              let fragment = library.makeFunction(name: "fragment_depth_plane") else { return nil }
        let desc = MTLRenderPipelineDescriptor()
        desc.label = "Multiplane · premultiplied composite"
        desc.vertexFunction = vertex; desc.fragmentFunction = fragment
        guard let color = desc.colorAttachments[0] else { return nil }
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let state = try? device.makeRenderPipelineState(descriptor: desc) else { return nil }
        irisPipeline = library.makeFunction(name: "cine_iris_gather").flatMap {
            try? device.makeComputePipelineState(function: $0)
        }
        self.device = device
        pipeline = state
    }

    private func prepare(width:Int,height:Int,required:Int,fixed:Int?) -> Bool {
        let exact = fixed ?? DepthOverscan.allocation(for:required)
        guard exact >= required else { return false }
        let sameSize = source?.width == width + padding * 2 && source?.height == height + padding * 2
        // Legacy frames can reuse a previous larger margin. A receiving
        // layer that samples a shared matte atlas must use this frame's
        // declared fixed margin, not the allocation from a previous focus pull.
        if sameSize, blurred != nil, required <= padding, fixed == nil || padding == exact { return true }
        padding = exact
        source = nil; blurred = nil
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: width + 2 * padding, height: height + 2 * padding, mipmapped: false)
        desc.storageMode = .private
        desc.usage = [.shaderRead, .renderTarget, .shaderWrite]
        source = device.makeTexture(descriptor: desc)
        desc.usage = [.shaderRead, .shaderWrite]
        blurred = device.makeTexture(descriptor: desc)
        return source != nil && blurred != nil
    }

    private func kernel(_ sigma: Float) -> MPSImageGaussianBlur {
        if let known = kernels[sigma] { return known }
        let filter = MPSImageGaussianBlur(device: device, sigma: sigma)
        filter.edgeMode = .zero
        if kernels.count >= 12 { kernels.removeAll(keepingCapacity: true) }
        kernels[sigma] = filter
        return filter
    }

    /// Use only the existing two textures: prefilter the occupied sheet into
    /// the second, gather it back into the first, then composite once.
    private func defocus(_ band: DepthPlanes.Band, _ command: MTLCommandBuffer,
                         _ source: MTLTexture, _ blurred: MTLTexture) -> MTLTexture? {
        guard let iris = band.iris else {
            kernel(Float(band.sigma)).encode(commandBuffer: command,
                sourceTexture: source, destinationTexture: blurred)
            return blurred
        }
        guard let shader = irisPipeline else { return nil }
        let footprint = iris.footprint()
        let sigma = Float(footprint.prefilter * band.sigma * 2)
        let soften = sigma >= 0.25
        if soften {
            kernel(sigma).encode(commandBuffer: command,
                sourceTexture: source, destinationTexture: blurred)
        }
        let destination = soften ? source : blurred
        let tapScale = 2 * band.sigma * band.pupilSign
        let taps: [SIMD2<Float>] = footprint.taps.map {
            SIMD2<Float>(Float($0.x * tapScale), Float($0.y * tapScale))
        }
        guard !taps.isEmpty, let compute = command.makeComputeCommandEncoder() else { return nil }
        compute.label = "Multiplane · finite pupil"
        compute.setComputePipelineState(shader)
        compute.setTexture(soften ? blurred : source, index: 0)
        compute.setTexture(destination, index: 1)
        taps.withUnsafeBufferPointer { samples in
            compute.setBytes(samples.baseAddress!,
                length: samples.count * MemoryLayout<SIMD2<Float>>.stride, index: 0)
        }
        var count = UInt32(taps.count)
        compute.setBytes(&count, length: MemoryLayout<UInt32>.stride, index: 1)
        let width = shader.threadExecutionWidth
        let height = max(1, min(8, shader.maxTotalThreadsPerThreadgroup/width))
        let group = MTLSize(width:width, height:height, depth:1)
        let grid = MTLSize(width:(destination.width+width-1)/width,
                           height:(destination.height+height-1)/height, depth:1)
        compute.dispatchThreadgroups(grid, threadsPerThreadgroup: group)
        compute.endEncoding()
        return destination
    }

    /// Return a live encoder so a parent scope can composite another
    /// isolated group into the same destination. Only *sheet* callbacks
    /// run with the scratch pair live; nested mixed folders never recurse
    /// through a blurred pass. Failure consumes the active encoder.
    func composite(_ bands: [DepthPlanes.Band], into initial: MTLRenderCommandEncoder,
                   destination: MTLRenderPassDescriptor, command: MTLCommandBuffer,
                   transform: Renderer.ViewTransform, fixedPadding:Int? = nil,
                   draw: (Range<Int>, Renderer.ViewTransform, MTLRenderCommandEncoder, MTLRenderPassDescriptor) -> MTLRenderCommandEncoder?) -> MTLRenderCommandEncoder? {
        guard let attachment = destination.colorAttachments[0], let target = attachment.texture,
              let maxPadding = bands.map({ $0.padding }).max(),
              prepare(width:target.width,height:target.height,required:maxPadding,fixed:fixedPadding),
              let source, let blurred else {
            initial.endEncoding()
            return nil
        }
        var extended = transform
        extended.width = Double(source.width)
        extended.height = Double(source.height)
        var canvas = initial
        for band in bands {
            if band.sigma == 0 {
                guard let next = draw(band.range, transform, canvas, destination) else { return nil }
                canvas = next
                continue
            }
            canvas.endEncoding()
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = source
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            guard let isolated = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
            isolated.label = "Multiplane · isolated layer stack"
            guard let filled = draw(band.range, extended, isolated, pass) else { return nil }
            filled.endEncoding()
            guard let resolved = defocus(band, command, source, blurred) else { return nil }
            attachment.loadAction = .load
            guard let resumed = command.makeRenderCommandEncoder(descriptor: destination) else { return nil }
            canvas = resumed
            canvas.setRenderPipelineState(pipeline)
            canvas.setFragmentTexture(resolved, index: 0)
            var margin = UInt32(padding)
            canvas.setFragmentBytes(&margin, length: MemoryLayout<UInt32>.size, index: 0)
            canvas.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        return canvas
    }
}
