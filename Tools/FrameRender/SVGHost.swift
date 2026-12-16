import Foundation
#if canImport(AnimuseSVGHost)
import AnimuseSVGHost
#endif

/// Separate platform adapter: iOS uses the app's Metal renderer instead.
enum SVGHost {
    static var canRenderBitmaps: Bool {
        #if canImport(AnimuseSVGHost) && _endian(little)
        true
        #else
        false
        #endif
    }

    #if canImport(AnimuseSVGHost) && _endian(little)
    private final class PlateBytes {
        let bytes:Data
        var position = 0
        init(_ bytes:Data) { self.bytes = bytes }
    }
    #endif

    /// librsvg may replace an undecodable embedded image with transparent
    /// paint. Assert the complete small PNG decode before starting an output
    /// transaction, so malformed IDAT cannot silently change the matte.
    static func checkRaster(_ p:Project) throws {
        try StandaloneSVG.checkRaster(p)
        let ids = CompositeMaskGraph.pupilAlphaPlateIDs(in:p)
        guard !ids.isEmpty else { return }
        #if canImport(AnimuseSVGHost) && _endian(little)
        for id in ids {
            guard let row = p.layer(id),
                  let asset = p.assets.first(where:{ $0.id == row.assetID }),
                  let data = Data(base64Encoded:asset.pngBase64) else { throw MaskStackEdit.Problem.png }
            let state = PlateBytes(data)
            guard let decoded = cairo_image_surface_create_from_png_stream({ ctx,buf,count in
                // Cairo status 10 = CAIRO_STATUS_READ_ERROR.
                guard let ctx, let buf else { return 10 }
                let stream = Unmanaged<PlateBytes>.fromOpaque(ctx).takeUnretainedValue()
                let n = Int(count)
                guard n <= stream.bytes.count-stream.position else { return 10 }
                stream.bytes.copyBytes(to:UnsafeMutableBufferPointer(start:buf,count:n),
                                           from:stream.position..<stream.position+n)
                stream.position += n
                return 0
            },Unmanaged.passUnretained(state).toOpaque()) else { throw MaskStackEdit.Problem.png }
            defer { cairo_surface_destroy(decoded) }
            guard cairo_surface_status(decoded) == 0,
                  Double(cairo_image_surface_get_width(decoded)) == row.bounds.width,
                  Double(cairo_image_surface_get_height(decoded)) == row.bounds.height
            else { throw MaskStackEdit.Problem.png }
        }
        #else
        throw MaskStackEdit.Problem.png
        #endif
    }

    static func pixels(_ project: Project, _ t: Double, _ width: Int, _ height: Int) throws -> [UInt8] {
        try pixels(project,t,width,height,projectedRasters:[:])
    }

    static func pixels(_ project: Project, _ t: Double, _ width: Int, _ height: Int,
                       projectedRasters: [UUID:StandaloneSVG.ProjectedRaster]) throws -> [UInt8] {
        if CompositeMaskGraph.usesSampledPupil(project) {
            guard projectedRasters.isEmpty else { throw ProjectedPupil.Problem.shutterBackend }
            return try ProjectedPupil.renderTemporal(project,time:t,width:width,height:height,sample:pupilRay)
        }
        return try ray(project,t,width,height,projectedRasters:projectedRasters,pupil:nil)
    }

    /// A complete raster frame; preserve the existing single-pose API
    /// for callers that own temporal sampling of ordinary projects.
    static func exposedPixels(_ project:Project,_ time:Double,_ width:Int,_ height:Int) throws -> [UInt8] {
        if CompositeMaskGraph.usesSampledPupil(project) { return try pixels(project,time,width,height) }
        return try FilmExposureRenderer.render(project:project,time:time,width:width,height:height,sample:pixels)
    }

    static func pupilRay(_ project:Project,_ time:Double,_ width:Int,_ height:Int,_ tap:Vec2) throws -> [UInt8] {
        guard project.camera.exposure?.active != true else { throw ProjectedPupil.Problem.shutterBackend }
        return try ray(project,time,width,height,projectedRasters:[:],pupil:tap)
    }

    private static func ray(_ project:Project,_ t:Double,_ width:Int,_ height:Int,
                            projectedRasters:[UUID:StandaloneSVG.ProjectedRaster],pupil:Vec2?) throws -> [UInt8] {
        #if canImport(AnimuseSVGHost) && _endian(little)
        let source = try StandaloneSVG.rasterDocument(project,time:t,projectedRasters:projectedRasters,
                                                       bitmapSize:(width,height),pupil:pupil)
        // Keep the original fit and optical center even at fractional output
        // scales. Rendering first into the final-size Cairo surface would
        // erase the contributions of off-canvas alpha to a blurred eye.
        let scale = min(Double(width)/project.canvasWidth,Double(height)/project.canvasHeight)
        let gutter = source.margin * scale
        guard (1...16_384).contains(width), (1...16_384).contains(height),
              let margin = Int(exactly:ceil(gutter-1e-9)), (0...8_192).contains(margin)
        else { throw FrameDeliveryProblem.pixels }
        let paddedWidth = width + 2 * margin, paddedHeight = height + 2 * margin
        guard paddedWidth <= 16_384, paddedHeight <= 16_384, paddedWidth * paddedHeight <= 48 * 1024 * 1024
        else { throw FrameDeliveryProblem.pixels }
        // librsvg rounds very small Gaussian kernels almost to a hard
        // edge. Resolve these at a denser grid if the scratch budget
        // permits, then average *premultiplied* pixels only once.
        var factor = 1
        if let sigma = source.minimumSigma {
            while factor < 4, sigma * scale * Double(factor) < 4,
                  max(paddedWidth,paddedHeight) * (factor+1) <= 16_384,
                  paddedWidth * paddedHeight * (factor+1) * (factor+1) <= 3_145_728 {
                factor += 1
            }
        }
        let w = paddedWidth * factor, h = paddedHeight * factor
        let handle = source.svg.withUnsafeBytes { bytes in
            rsvg_handle_new_from_data(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, nil)
        }
        guard let handle else { throw FrameDeliveryProblem.pixels }
        defer { g_object_unref(handle) }
        var bgra = [UInt8](repeating: 0, count: w * h * 4)
        try bgra.withUnsafeMutableBufferPointer { pixels in
            // CAIRO_FORMAT_ARGB32 is premultiplied BGRA on little endian.
            guard let surface = cairo_image_surface_create_for_data(pixels.baseAddress, 0, Int32(w),
                Int32(h), Int32(w * 4)) else { throw FrameDeliveryProblem.pixels }
            defer { cairo_surface_destroy(surface) }
            guard cairo_surface_status(surface) == 0, let cr = cairo_create(surface) else {
                throw FrameDeliveryProblem.pixels
            }
            defer { cairo_destroy(cr) }
            let inset = (Double(margin) - gutter) * Double(factor)
            var viewport = FrameViewport(x:inset,y:inset,width:Double(w)-2*inset,height:Double(h)-2*inset)
            guard cairo_status(cr) == 0,
                  rsvg_handle_render_document(handle, cr, &viewport, nil) != 0,
                  cairo_status(cr) == 0 else { throw FrameDeliveryProblem.pixels }
            cairo_surface_flush(surface)
            guard cairo_surface_status(surface) == 0 else { throw FrameDeliveryProblem.pixels }
        }
        guard margin > 0 || factor > 1 else { return bgra }
        var cropped = [UInt8]()
        cropped.reserveCapacity(4 * width * height)
        for row in margin..<(margin + height) {
            if row & 63 == 0 { try Task.checkCancellation() }
            let start = (row*w + margin) * factor * 4
            if factor == 1 {
                cropped.append(contentsOf:bgra[start..<(start + width*4)])
                continue
            }
            let count = factor*factor
            for x in 0..<width {
                var sum = SIMD4<Int>(repeating:count/2)
                for dy in 0..<factor {
                    let base = start + (dy*w + x*factor)*4
                    for i in stride(from:base,to:base+factor*4,by:4) {
                        sum &+= SIMD4(Int(bgra[i]),Int(bgra[i+1]),Int(bgra[i+2]),Int(bgra[i+3]))
                    }
                }
                for c in 0..<4 { cropped.append(UInt8(sum[c]/count)) }
            }
        }
        return cropped
        #else
        throw CLIProblem("This build is SVG-only. Build with librsvg 2.46+ and Cairo on a little-endian host for bitmap outputs.")
        #endif
    }
}
