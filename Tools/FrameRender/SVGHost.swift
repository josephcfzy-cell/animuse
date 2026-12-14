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

    static func pixels(_ project: Project, _ t: Double, _ width: Int, _ height: Int) throws -> [UInt8] {
        try pixels(project,t,width,height,projectedRasters:[:])
    }

    static func pixels(_ project: Project, _ t: Double, _ width: Int, _ height: Int,
                       projectedRasters: [UUID:StandaloneSVG.ProjectedRaster]) throws -> [UInt8] {
        #if canImport(AnimuseSVGHost) && _endian(little)
        let svg = try StandaloneSVG.encode(project,time:t,projectedRasters:projectedRasters)
        let handle = svg.withUnsafeBytes { bytes in
            rsvg_handle_new_from_data(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, nil)
        }
        guard let handle else { throw FrameDeliveryProblem.pixels }
        defer { g_object_unref(handle) }
        var bgra = [UInt8](repeating: 0, count: width * height * 4)
        try bgra.withUnsafeMutableBufferPointer { pixels in
            // CAIRO_FORMAT_ARGB32 is premultiplied BGRA on little endian.
            guard let surface = cairo_image_surface_create_for_data(pixels.baseAddress, 0, Int32(width),
                Int32(height), Int32(width * 4)) else { throw FrameDeliveryProblem.pixels }
            defer { cairo_surface_destroy(surface) }
            guard cairo_surface_status(surface) == 0, let cr = cairo_create(surface) else {
                throw FrameDeliveryProblem.pixels
            }
            defer { cairo_destroy(cr) }
            var viewport = FrameViewport(x: 0, y: 0, width: Double(width), height: Double(height))
            guard cairo_status(cr) == 0,
                  rsvg_handle_render_document(handle, cr, &viewport, nil) != 0,
                  cairo_status(cr) == 0 else { throw FrameDeliveryProblem.pixels }
            cairo_surface_flush(surface)
            guard cairo_surface_status(surface) == 0 else { throw FrameDeliveryProblem.pixels }
        }
        return bgra
        #else
        throw CLIProblem("This build is SVG-only. Build with librsvg 2.46+ and Cairo on a little-endian host for bitmap outputs.")
        #endif
    }
}
