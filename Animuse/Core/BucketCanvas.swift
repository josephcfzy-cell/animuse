import Foundation

/// A frozen, premultiplied BGRA frame of the actual scene. This has no URL or
/// file parameter: both the native tool and a planned edit use the same project.
struct BucketCanvas {
    let pixels:[UInt8]
    let width:Int
    let height:Int
    let localToPixel:AffineTransform

    func trace(seed:Vec2,gap:Double,color:String) throws -> VectorShape {
        guard width > 2, height > 2, width <= 2048, height <= 2048,
              width*height <= 1_600_000, pixels.count == width*height*4,
              VectorPointAnimation.valid(seed), (0...16).contains(gap), VectorBucket.srgb(color),
              abs(localToPixel.a*localToPixel.d-localToPixel.b*localToPixel.c) > 1e-8 else { throw VectorBucket.Problem.canvas }
        let point = localToPixel.apply(seed)
        guard point.x >= 0, point.y >= 0, point.x < Double(width), point.y < Double(height) else { throw VectorBucket.Problem.seed }
        let origin = Int(point.y)*width+Int(point.x)
        let index = 4*origin
        let b = Int(pixels[index]), g = Int(pixels[index+1]), r = Int(pixels[index+2]), a = Int(pixels[index+3])
        // Compare to the original sample, never to the previous pixel: a long
        // gradual ramp cannot carry a fill over the whole photograph.
        var grid = [UInt8](repeating:0,count:width*height)
        for i in grid.indices {
            let j = 4*i
            if abs(Int(pixels[j])-b) > 16 || abs(Int(pixels[j+1])-g) > 16 ||
               abs(Int(pixels[j+2])-r) > 16 || abs(Int(pixels[j+3])-a) > 16 { grid[i] = 1 }
        }
        let step = sqrt(abs(localToPixel.a*localToPixel.d-localToPixel.b*localToPixel.c))
        return try VectorBucket.region(grid:grid,w:width,h:height,origin:origin,gap:gap*step,color:color,
                                       localPoint: localToPixel.inverted.apply)
    }

    static func capture(layerID:UUID,time:Double,in p:Project) throws -> BucketCanvas {
        #if os(iOS) && canImport(MetalKit)
        guard (1...100_000).contains(p.canvasWidth), (1...100_000).contains(p.canvasHeight),
              time.isFinite, time >= 0, time <= p.duration else { throw VectorBucket.Problem.input }
        let pose = Pose(project:p,time:time)
        let m = try VectorBucket.mapping(layerID,pose:pose)
        // Trace the current camera frame, not a multi-sample shutter or film
        // grain. Current image/video samples, text, shadows and mattes remain.
        var source = p
        source.camera.exposure = nil
        let fit = min(1.0,1200/max(p.canvasWidth,p.canvasHeight))
        let w = Int((fit*p.canvasWidth).rounded()), h = Int((fit*p.canvasHeight).rounded())
        guard w > 2, h > 2, let renderer = Renderer.make() else { throw VectorBucket.Problem.canvas }
        renderer.prepare(project:source,streamingShotAssets:true)
        guard let pixels = renderer.renderBGRA(project:source,time:time,width:w,height:h) else { throw VectorBucket.Problem.canvas }
        let scale = max(0.01,Double(w)/p.canvasWidth*pose.camera.zoom)
        let view = AffineTransform.translation(Vec2(Double(w)/2,Double(h)/2)) *
            .scale(scale,scale) * .translation(-pose.camera.center)
        return Self(pixels:pixels,width:w,height:h,localToPixel:view*m)
        #else
        throw VectorBucket.Problem.canvas
        #endif
    }
}
