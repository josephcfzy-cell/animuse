import Foundation

/// Desktop reference path for the same per-eye mesh samples as the app.
enum StereoHost {
    static func pixels(_ project: Project, _ time: Double, _ width: Int, _ height: Int) throws -> [UInt8] {
        guard (1...16_384).contains(width), (1...16_384).contains(height), width*height <= 9_437_184 else {
            throw StereoDelivery.Problem.pixels
        }
        if CompositeMaskGraph.usesSampledPupil(project) { return try SVGHost.pixels(project,time,width,height) }
        return try StereoMeshFrame.render(project:project,time:time,width:width,height:height) { p,t,w,h,mesh in
            guard let mesh, !mesh.plates.isEmpty else { return try SVGHost.pixels(p,t,w,h) }
            var images = [UUID:StandaloneSVG.ProjectedRaster](), pixels = 12_582_912
            for plate in mesh.plates {
                try Task.checkCancellation()
                let layer = p.layers[plate.index]
                guard !layer.effectSettings.isActive else {
                    throw FrameDeliveryProblem.unsupported("透视下的三维层特效「\(layer.name)」")
                }
                images[layer.id] = try projectPlate(plate,layer:layer,pose:mesh.pose,width:w,height:h,remaining:&pixels)
            }
            return try SVGHost.pixels(p,t,w,h,projectedRasters:images)
        }
    }

    private static func projectPlate(_ plate: StereoMeshFrame.Plate, layer: Layer, pose: Pose,
                                     width: Int, height: Int, remaining: inout Int) throws -> StandaloneSVG.ProjectedRaster {
        guard let pin = pose.depthPlanes?[layer.id]?.pinhole,
              let placement = pose.layerTransform[layer.id] else { throw MeshStage.Failure.stageCamera }
        if pin.edgeOn { return .empty }
        let p = pose.project
        let size = Vec2(p.canvasWidth,p.canvasHeight)
        let scale = min(Double(width)/size.x,Double(height)/size.y)
        let offset = (Vec2(Double(width),Double(height))-size*scale)/2
        let camera = pose.camera, zoom = max(0.01,camera.zoom)
        let b = layer.bounds
        let inverse = placement.inverted
        // Intersect the homography's four-corner envelope with the output.
        // If a corner crosses the near plane, inverse tests handle clipping
        // within the viewport instead of extrapolating from clipped corners.
        let vertices = [Vec2(b.minX,b.minY),Vec2(b.maxX,b.minY),Vec2(b.maxX,b.maxY),Vec2(b.minX,b.maxY)]
        let projected = vertices.compactMap { v in
            pin.screen(placement.apply(v)).map { (($0-camera.center)*zoom+size/2)*scale+offset }
        }
        let l,r,t,d: Int
        if projected.count == 4 {
            guard projected.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw MeshStage.Failure.stageFraming }
            let box = Rect.bounding(points:projected)
            func bound(_ n: Double, upper: Int) -> Int { Int(max(0,min(Double(upper),n))) }
            l = bound(floor(box.minX),upper:width); r = bound(ceil(box.maxX),upper:width)
            t = bound(floor(box.minY),upper:height); d = bound(ceil(box.maxY),upper:height)
        } else { l=0; r=width; t=0; d=height }
        guard l < r, t < d else { return .empty }
        let w = r-l, h = d-t
        guard w*h <= remaining else { throw StereoMeshFrame.Problem.budget }
        remaining -= w*h
        let n = plate.side
        var rgba = [UInt8](repeating:0,count:4*w*h)
        func value(_ x: Int,_ y: Int) -> SIMD4<Double> {
            guard (0..<n).contains(x), (0..<n).contains(y) else { return .zero }
            let i = (y*n+x)*4, a = Double(plate.rgba[i+3])
            return SIMD4(Double(plate.rgba[i])*a,Double(plate.rgba[i+1])*a,Double(plate.rgba[i+2])*a,a)
        }
        for y in t..<d {
            if y & 31 == 0 { try Task.checkCancellation() }
            for x in l..<r {
                let screen = ((Vec2(Double(x)+0.5,Double(y)+0.5)-offset)/scale-size/2)/zoom+camera.center
                guard let source = pin.unproject(screen) else { continue }
                let local = inverse.apply(source)
                guard b.contains(local) else { continue }
                let u = (local.x-b.minX)/b.width*Double(n)-0.5
                let v = (local.y-b.minY)/b.height*Double(n)-0.5
                let ix = Int(floor(u)), iy = Int(floor(v)), fx = u-Double(ix), fy = v-Double(iy)
                let a = value(ix,iy)*(1-fx)+value(ix+1,iy)*fx
                let q = value(ix,iy+1)*(1-fx)+value(ix+1,iy+1)*fx
                let rgbaSample = a*(1-fy)+q*fy
                let alpha = Int(rgbaSample.w.rounded())
                guard alpha > 0 else { continue }
                let i = ((y-t)*w+x-l)*4
                for c in 0..<3 { rgba[i+c] = UInt8(clamping:Int((rgbaSample[c]/rgbaSample.w).rounded())) }
                rgba[i+3] = UInt8(clamping:alpha)
            }
        }
        let origin = (Vec2(Double(l),Double(t))-offset)/scale
        let extent = Vec2(Double(w),Double(h))/scale
        let box = Rect(minX:origin.x,minY:origin.y,maxX:origin.x+extent.x,maxY:origin.y+extent.y)
        let frame = APNGEncoder.Frame(rgba:rgba,width:w,height:h,delayNum:1,delayDen:1)
        let png = APNGEncoder.encode(frames:[frame])
        guard !png.isEmpty else { throw FrameDeliveryProblem.pixels }
        return .init(box:box,png:png)
    }
}
