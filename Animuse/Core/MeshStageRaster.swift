import Foundation

extension MeshStage {
    struct Projection {
        let transformed: [Point]
        /// x and y in output pixels, z holds reciprocal eye-space depth.
        let projected: [Point]
    }

    /// Legacy point inspector. Off-frustum points can be outside the bitmap;
    /// unlike the rasterizer this call never synthesizes new edge vertices.
    func project(frame: Int, pixels: Int) throws -> Projection {
        try validate()
        guard (0..<frames).contains(frame), (16...2048).contains(pixels) else { throw Failure.input }
        let points = try eyePoints(sceneObject(0),frame: frame)
        let half = Double(pixels)*0.5, focal = Double(pixels)*(scene?.focal ?? 1.22)
        let projected = try points.map { v -> Point in
            guard v.z < 0 else { throw Failure.empty }
            let q = -1/v.z
            return Point(half+v.x*focal*q,half-v.y*focal*q,q)
        }
        return Projection(transformed: points.map { $0+Point(0,0,distance) },projected: projected)
    }

    private struct Texture {
        let width: Int
        let height: Int
        let bytes: [UInt8]
        let tile: Bool

        init(_ surface: Surface, tile: Bool) {
            self.tile = tile
            width = surface.width; height = surface.height; bytes = Array(surface.rgba)
        }

        /// Interpolate premultiplied samples, then unassociate. Alpha-to-
        /// coverage gives cutout objects proper depth without sorting layers.
        func sample(_ uv: Point, tint: Point, x: Int, y: Int, blend: Bool) -> (UInt32,Double)? {
            guard uv.z > 0 else { return nil }
            // Wrapping applies to *both* bilinear neighbours, rather than
            // snapping to the first/last texel at each repeat boundary.
            func address(_ n: Double,_ size: Int) -> (Int,Int,Double) {
                if tile {
                    let x = (n-floor(n))*Double(size)-0.5
                    let i = Int(floor(x))
                    return ((i+size)%size,(i+1)%size,x-floor(x))
                }
                let x = max(0,min(Double(size-1),n*Double(size)-0.5))
                let i = Int(x)
                return (i,min(i+1,size-1),x-Double(i))
            }
            let (ix,jx,rx) = address(uv.x/uv.z,width)
            let (iy,jy,ry) = address(uv.y/uv.z,height)
            let a = (iy*width+ix)*4, b = (iy*width+jx)*4
            let d = (jy-iy)*width*4
            func value(_ i: Int) -> Double {
                let top = Double(bytes[a+i])*(1-rx) + Double(bytes[b+i])*rx
                let bottom = Double(bytes[a+d+i])*(1-rx) + Double(bytes[b+d+i])*rx
                return top*(1-ry) + bottom*ry
            }
            let alpha = value(3)
            let rank = (((x ^ y) & 1) << 1) | (y & 1)
            guard alpha > 0, blend || alpha >= 32+Double(rank)*64 else { return nil }
            func channel(_ k: Int) -> UInt32 {
                UInt32(min(255,0.5+255*value(k)*tint[k]/alpha))
            }
            return ((channel(0)<<16) | (channel(1)<<8) | channel(2),alpha/255)
        }
    }

    private struct DepthBuffer {
        let size: Int
        let focal: Double
        var depth: [Double]
        var surface: [UInt32]
        var covered = false

        // An A-buffer, allocated only for translucent scenes. Transparent
        // fragments are inserted far-to-near in each subsample's short list,
        // never by sorting the centre of an entire layer or triangle.
        struct Fragment {
            let q: Double
            let argb: UInt32
            var next: Int32
        }
        var heads: [Int32] = []
        var fragments: [Fragment] = []

        mutating func add(_ index: Int, q: Double, pixel: UInt32, alpha: UInt32) throws {
            // At most 16 MiB of fragment payload and 16 MiB for heads. This is
            // a refusal, not a silent approximation, beyond the linked budget.
            guard fragments.count < 1_048_576 else { throw Failure.limit }
            if heads.isEmpty { heads = [Int32](repeating: -1,count: depth.count) }
            let argb = (alpha << 24) | pixel
            var curr = heads[index], prev: Int32 = -1, count = 0
            while curr >= 0 {
                count += 1
                guard count <= 63 else { throw Failure.limit }
                let f = fragments[Int(curr)]
                if f.q > q || (f.q == q && f.argb > argb) { break }
                prev = curr; curr = f.next
            }
            let entry = Int32(fragments.count)
            fragments.append(Fragment(q:q,argb:argb,next:curr))
            if prev == -1 { heads[index] = entry } else { fragments[Int(prev)].next = entry }
            covered = true
        }

        /// The final opaque Z is known here even if a transparent fragment
        /// arrived first. Composite premultiplied values in working sRGB,
        /// unassociate only when resolving the complete output pixel.
        func resolve(_ index: Int) throws -> SIMD4<Double> {
            func color(_ c: UInt32) -> SIMD4<Double> {
                SIMD4(Double((c >> 16)&255),Double((c >> 8)&255),Double(c&255),1)
            }
            let z = depth[index]
            var value = z > 0 ? color(surface[index]) : .zero
            var curr = heads[index], count = 0
            while curr >= 0 {
                count += 1
                guard count <= 64 else { throw Failure.limit }
                let f = fragments[Int(curr)]
                if f.q > z+1e-12 {
                    let a = Double(f.argb >> 24)/255
                    value = color(f.argb)*a + value*(1-a)
                }
                curr = f.next
            }
            return value
        }

        init(size: Int, focal: Double) {
            self.size = size
            self.focal = focal*Double(size)
            depth = [Double](repeating: 0,count: size*size)
            surface = [UInt32](repeating: 0,count: size*size)
        }

        func screen(_ v: Point) -> Point {
            let q = -1/v.z, half = Double(size)*0.5
            return Point(half+v.x*focal*q,half-v.y*focal*q,q)
        }

        mutating func draw(_ first: Corner, _ second: Corner, _ third: Corner,
                           shade: UInt32, texture: Texture?, tint: Point, blendAlpha: Double?, remaining: inout Int) throws {
            let a = screen(first.p), b = screen(second.p), c = screen(third.p)
            let xMin = max(0,Int(floor(min(a.x,b.x,c.x)))), xMax = min(size-1,Int(ceil(max(a.x,b.x,c.x))))
            let yMin = max(0,Int(floor(min(a.y,b.y,c.y)))), yMax = min(size-1,Int(ceil(max(a.y,b.y,c.y))))
            guard xMin <= xMax, yMin <= yMax else { return }
            let dx = b.x-a.x, dy = b.y-a.y, ex = c.x-a.x, ey = c.y-a.y
            let det = dx*ey-dy*ex
            guard abs(det) > 1e-10 else { return }
            // A shared edge belongs to precisely one triangle. Otherwise a
            // diagonal through a pixel doubles its opacity on the seam.
            func owns(_ p: Point,_ q: Point) -> Bool {
                let p0 = det > 0 ? p : q, p1 = det > 0 ? q : p
                return p0.y < p1.y || (p0.y == p1.y && p0.x < p1.x)
            }
            let edgeS = owns(c,a), edgeR = owns(a,b), edgeA = owns(b,c)
            let cost = (xMax-xMin+1)*(yMax-yMin+1)
            guard remaining >= cost else { throw Failure.limit }
            remaining -= cost
            let inv = 1/det, db = b.z-a.z, dc = c.z-a.z
            let uv = first.uv*a.z, du = second.uv*b.z-uv, dv = third.uv*c.z-uv
            for y in yMin...yMax {
                if y % 64 == 0 { try Task.checkCancellation() }
                let ry = Double(y)+0.5-a.y
                for x in xMin...xMax {
                    let rx = Double(x)+0.5-a.x
                    let s = (rx*ey-ry*ex)*inv, r = (ry*dx-rx*dy)*inv
                    if s < -1e-10 || r < -1e-10 || s+r > 1+1e-10 { continue }
                    if blendAlpha != nil && ((s <= 1e-10 && !edgeS) || (r <= 1e-10 && !edgeR) ||
                        (s+r >= 1-1e-10 && !edgeA)) { continue }
                    let reciprocal = a.z+s*db+r*dc, index = y*size+x
                    let delta = reciprocal-depth[index]
                    if delta < -1e-12 { continue }
                    var pixel = shade, aTex = 1.0
                    if let texture {
                        guard let mapped = texture.sample(uv+du*s+dv*r,tint: tint,x: x,y: y,blend: blendAlpha != nil) else { continue }
                        pixel = mapped.0; aTex = mapped.1
                    }
                    if let blendAlpha {
                        let alpha = UInt32(max(0,min(255,blendAlpha*aTex*255+0.5)))
                        if alpha == 0 { continue }
                        if alpha < 255 {
                            try add(index,q: reciprocal,pixel: pixel,alpha: alpha)
                            continue
                        }
                    }
                    // Stable exact/coplanar tie, not an order-dependent overwrite.
                    if delta > 1e-12 || pixel > surface[index] {
                        depth[index] = reciprocal
                        surface[index] = pixel
                        covered = true
                    }
                }
            }
        }
    }

    /// One 2×2 MSAA reciprocal-Z buffer across every object. Intersections
    /// need neither centroid sorting nor an assumed ordering of shape layers.
    func rgba(frame: Int, side output: Int, remaining: inout Int, camera: StageEye? = nil) throws -> [UInt8] {
        try validate()
        guard (0..<frames).contains(frame), (16...1024).contains(output) else { throw Failure.input }
        try Task.checkCancellation()
        guard projectRadius == camera?.radius else { throw Failure.stageCamera }
        if projectPupil == true {
            guard let camera, !camera.pupil.isEmpty else { throw Failure.stagePupil }
            return try integratePupil(camera,frame:frame,side:output,remaining:&remaining)
        }
        return try rayRGBA(frame:frame,side:output,remaining:&remaining,camera:camera)
    }

    /// Resolve visibility and translucent intersections separately for every
    /// point of the aperture. A foreground edge must reveal the background
    /// on some rays instead of dragging its color across an already flat PNG.
    /// Accumulate coverage-premultiplied *linear* color, return straight sRGB.
    private func integratePupil(_ eye: StageEye, frame:Int,side:Int,remaining:inout Int) throws -> [UInt8] {
        guard (1...44).contains(eye.pupil.count), side*side*eye.pupil.count <= 16_777_216
        else { throw Failure.limit }
        let n = eye.pupil.count
        let count = side*side
        var pixels = [SIMD4<UInt32>](repeating:.zero,count:count)
        // 44 × 255 × 65535 fits even with all rays at peak radiance.
        let table = Self.linearLight
        for tap in eye.pupil {
            try Task.checkCancellation()
            var sub = eye
            sub.ray = tap
            let rgba = try rayRGBA(frame:frame,side:side,remaining:&remaining,camera:sub)
            for i in 0..<count {
                let j = i*4, alpha = UInt32(rgba[j+3])
                if alpha == 0 { continue }
                pixels[i].x += table[Int(rgba[j])]*alpha
                pixels[i].y += table[Int(rgba[j+1])]*alpha
                pixels[i].z += table[Int(rgba[j+2])]*alpha
                pixels[i].w += alpha
            }
        }
        var image = [UInt8](repeating:0,count:count*4)
        for i in 0..<count {
            if i % 8192 == 0 { try Task.checkCancellation() }
            let v = pixels[i]
            let alpha = (Int(v.w)+n/2)/n
            if alpha == 0 { continue }
            for c in 0..<3 {
                let light = Double(v[c])/(65535*Double(v.w))
                let srgb = light <= 0.0031308 ? 12.92*light : 1.055*pow(light,1/2.4)-0.055
                image[4*i+c] = UInt8(clamping:Int(255*srgb+0.5))
            }
            image[4*i+3] = UInt8(alpha)
        }
        return image
    }

    private static let linearLight: [UInt32] = (0...255).map { byte in
        let s = Double(byte)/255
        let x = s <= 0.04045 ? s/12.92 : pow((s+0.055)/1.055,2.4)
        return UInt32(65535*x + 0.5)
    }

    private func rayRGBA(frame:Int,side output:Int,remaining:inout Int,camera:StageEye?) throws -> [UInt8] {
        let size = output*2
        var layout = scene ?? Layout()
        if camera != nil {
            layout.focal = 1
            layout.near = PlaneHomography.near
            layout.far = StageEye.far
        }
        let planes = Self.frustum(layout)
        let angle = light * .pi/180
        let direction = Point(sin(angle)*0.8,0.6,cos(angle)*0.8)
        let h = direction + Point(0,0,1)
        let halfVector = h/Self.length(h)
        var buffer = DepthBuffer(size: size,focal: layout.focal)
        for object in 0..<objectCount {
            let part = try sceneObject(object)
            let vertices: [Point], lighting: [Point]
            if let camera {
                // Raster coordinates include an oblique shear. Transforming
                // normals with that shear would make a static light swim.
                let points = try worldPoints(part,frame: frame)
                vertices = try points.map(camera.project)
                lighting = points.map { $0 - camera.localEye }
            } else {
                vertices = try eyePoints(part,frame: frame)
                lighting = vertices
            }
            let atlas = part.pose.atlas
            let texture = part.pose.map.map { Texture($0,tile: atlas?.tile == 1) }
            let uv = texture != nil && part.source == "quad" ? Self.quadUV(vertices) : []
            let texcoords = texture == nil ? [] : atlas?.transformed() ?? []
            let rgb = HexColor.parse(part.color)
            let base = Point(rgb.r,rgb.g,rgb.b)
            for (i,t) in part.triangles.enumerated() {
                if i % 64 == 0 { try Task.checkCancellation() }
                let u = lighting[t.x], v = lighting[t.y], w = lighting[t.z]
                let raw = Self.cross(v-u,w-u)
                let norm = Self.length(raw)
                guard norm > 0 else { continue }
                let faces = atlas?.faces[i]
                let material = faces?.x == -1 ? nil : texture
                func corner(_ j: Int) -> Corner {
                    let index = t[j]
                    if let faces, material != nil {
                        let q = texcoords[faces[j]]
                        return Corner(p: vertices[index],uv: Point(q.x,1-q.y,1))
                    }
                    return Corner(p: vertices[index],uv: uv.isEmpty ? .zero : uv[index])
                }
                let polygon = Self.clip([corner(0),corner(1),corner(2)],to: planes)
                guard polygon.count >= 3 else { continue }
                var normal = raw/norm
                if Self.dot(normal,-u) < 0 { normal = -normal }
                let gain = 0.32+0.68*max(0,Self.dot(normal,direction))
                let gloss = 0.17*pow(max(0,Self.dot(normal,halfVector)),26)
                let lamp = base*gain + Point(repeating: gloss)
                func channel(_ d: Double) -> UInt32 { UInt32(min(255,max(0,d*255+0.5))) }
                let shade = (channel(lamp.x)<<16) | (channel(lamp.y)<<8) | channel(lamp.z)
                for k in 2..<polygon.count {
                    try buffer.draw(polygon[0],polygon[k-1],polygon[k],
                                    shade: shade,texture: material,tint: base,blendAlpha: part.pose.blendAlpha,remaining: &remaining)
                }
            }
        }
        // A moving object can enter or leave the camera frustum. Its offscreen
        // samples are transparent, not an error or a stale copy of the last pose.
        guard buffer.covered || scene != nil else { throw Failure.empty }
        let depth = buffer.depth, surface = buffer.surface
        var rgba = [UInt8](repeating: 0,count: output*output*4)
        for y in 0..<output {
            if y % 64 == 0 { try Task.checkCancellation() }
            for x in 0..<output {
                let index = 2*(y*size+x)
                if !buffer.heads.isEmpty {
                    var total = SIMD4<Double>.zero
                    for d in 0..<4 { total += try buffer.resolve(index+(d/2)*size+d%2) }
                    guard total.w > 0 else { continue }
                    let dest = (y*output+x)*4
                    for c in 0..<3 { rgba[dest+c] = UInt8(min(255,0.5+total[c]/total.w)) }
                    rgba[dest+3] = UInt8(min(255,0.5+total.w*255/4))
                    continue
                }
                var n = 0, r = 0, g = 0, b = 0
                for d in 0..<4 {
                    let j = index + (d/2)*size + d%2
                    if depth[j] > 0 {
                        let c = surface[j]
                        r += Int(c>>16); g += Int((c>>8)&255); b += Int(c&255); n += 1
                    }
                }
                if n == 0 { continue }
                let dest = (y*output+x)*4
                rgba[dest] = UInt8((r+n/2)/n)
                rgba[dest+1] = UInt8((g+n/2)/n)
                rgba[dest+2] = UInt8((b+n/2)/n)
                rgba[dest+3] = UInt8((n*255+2)/4)
            }
        }
        return rgba
    }

    func png(frame: Int, side: Int, remaining: inout Int, camera: StageEye? = nil) throws -> Data {
        let pixels = try rgba(frame: frame, side: side, remaining: &remaining, camera: camera)
        #if canImport(UIKit) || MESH_SEQUENCE_PNG
        // Same straight-alpha, explicitly tagged sRGB encoder as native PNG export.
        return try SequencePNG.encodeStraight(pixels,width: side,height: side,color: .linearSRGB)
        #else
        // Minimal command-line Core clients omit the iOS export subsystem.
        // A single APNG frame is also a complete, lossless standard PNG.
        let f = APNGEncoder.Frame(rgba: pixels,width: side,height: side,delayNum: 1,delayDen: fps)
        return APNGEncoder.encode(frames: [f])
        #endif
    }
}
