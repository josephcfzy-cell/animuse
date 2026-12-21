import Foundation

/// Offline temporal supersampling. The callback must evaluate the actual pose,
/// camera, occlusion, masks and depth at *each requested second*, and return
/// display-encoded, premultiplied BGRA8. A still image blur is not a substitute.
enum FilmExposureRenderer {
    typealias Problem = FilmExposure.Problem
    typealias Sample = (Project, Double, Int, Int) throws -> [UInt8]

    /// Implicit shots use the same numbered markers written by the film director.
    /// "CUT" / "切镜" may be placed by hand; unrelated markers are not cuts.
    private static func cut(_ text: String) -> Bool {
        let label = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = label.prefix { !$0.isWhitespace && $0 != ":" && $0 != "：" }
        if first.uppercased() == "CUT" || first == "切镜" { return true }
        // The film director pads shot numbers ("02 · …"); the chat
        // DirectorStage does not ("2 · …"). Do not treat years or an
        // ordinary numbered note as a cut.
        return (1...2).contains(first.count) &&
            first.allSatisfy { $0.isASCII && $0.isNumber } &&
            label.dropFirst(first.count).hasPrefix(" · ")
    }

    /// Midpoint quadrature with equal weights. At a boundary, hold the last
    /// legal time in this shot, never blend two different shots or loop to zero.
    static func times(project p: Project, time t: Double, recipe r: FilmExposure) throws -> [Double] {
        let clock = try schedule(project: p, time: t, recipe: r)
        return clock.raw.map { clock.clipped($0) }
    }

    /// Render callback timestamps, including the temporal mesh used for
    /// rolling readout. Reuse this clock for local edit isolation proofs.
    static func meshTimes(project p:Project,time t:Double,recipe r:FilmExposure) throws -> [Double] {
        let clock = try schedule(project:p,time:t,recipe:r)
        guard let scan = r.readout,scan != 0 else { return clock.raw.map { clock.clipped($0) } }
        return rollingNodes(clock,seconds:scan/p.frameRate)
    }

    private struct Schedule {
        let raw: [Double]
        let lo, hi: Double
        func clipped(_ t: Double) -> Double { max(lo, min(hi, t)) }
    }

    /// Keep the raw times through row translation. Clipping before translation
    /// would pull held motion into an adjacent shot as the scan moves on.
    private static func schedule(project p: Project, time t: Double, recipe r: FilmExposure) throws -> Schedule {
        try r.validate()
        guard p.fps > 0, p.duration.isFinite, p.duration > 0, t.isFinite,
              t >= 0, t <= p.duration else { throw Problem.time }
        let centre = min(t, p.duration.nextDown)
        guard r.angle > 0 else { return Schedule(raw: [centre], lo: centre, hi: centre) }
        var lo = 0.0, hi = p.duration.nextDown
        for m in p.markersList where m.time > 0 && m.time < p.duration && cut(m.name) {
            if m.time <= centre { lo = max(lo, m.time) }
            else { hi = min(hi, m.time.nextDown) }
        }
        let rate = p.frameRate, duration = r.angle / (360 * rate)
        let start = centre + r.phase / rate - duration * 0.5
        let raw = (0..<r.samples).map { i -> Double in
            // Stratified inverse CDF. Equal energy per ray integrates the
            // chosen transmission function without biasing color or alpha.
            let u = (Double(i) + 0.5) / Double(r.samples)
            let phase:Double
            switch r.profile {
            case .triangle: phase = u < 0.5 ? sqrt(u/2) : 1-sqrt((1-u)/2)
            case .sine: phase = acos(1-2*u) / Double.pi
            case nil: return start + (Double(i) + 0.5) * duration / Double(r.samples)
            }
            return start + phase*duration
        }
        return Schedule(raw: raw, lo: lo, hi: hi)
    }

    /// A row integrates the same inverse-CDF shutter, shifted about the frame
    /// centre by the signed sensor scan. Reuse a bounded temporal mesh across
    /// rows and interpolate in premultiplied linear light. Keep every original
    /// sample as a node, so infinitesimal scans converge to the global shutter.
    /// Each kernel conserves both energy and its first temporal moment.
    private static func rollingNodes(_ clock: Schedule, seconds: Double) -> [Double] {
        let half = abs(seconds) * 0.5
        let extra = (clock.raw.count + 1) / 2
        var nodes = clock.raw
        for i in 1...extra {
            let distance = half * Double(i) / Double(extra)
            nodes.append(clock.raw[0] - distance)
            nodes.append(clock.raw[clock.raw.count-1] + distance)
        }
        // At most 33 unique full-frame evaluations, even for very tall images.
        return Array(Set(nodes.map { clock.clipped($0) })).sorted()
    }

    private static func rolling(_ clock: Schedule, seconds: Double, height: Int,
                                sample: (Double, [Float]) throws -> Void) throws {
        let nodes = rollingNodes(clock,seconds:seconds)
        var weights = [[Float]](repeating: [Float](repeating: 0, count: height), count: nodes.count)
        for row in 0..<height {
            if row & 63 == 0 { try Task.checkCancellation() }
            let shift = ((Double(row) + 0.5) / Double(height) - 0.5) * seconds
            var k = 0
            for t in clock.raw {
                let target = clock.clipped(t + shift)
                while k+1 < nodes.count && nodes[k+1] <= target { k += 1 }
                if k+1 == nodes.count || target <= nodes[k] {
                    weights[k][row] += 1
                } else {
                    let u = Float((target - nodes[k]) / (nodes[k+1] - nodes[k]))
                    weights[k][row] += 1-u
                    weights[k+1][row] += u
                }
            }
        }
        for i in nodes.indices where weights[i].contains(where: { $0 > 0 }) {
            try Task.checkCancellation()
            try sample(nodes[i], weights[i])
        }
    }

    /// Indexed by [alpha, channel], including non-canonical source pixels with
    /// RGB > alpha. Decode straight sRGB then premultiply in linear light.
    private static let linear: [Float] = (0..<65536).map { index in
        let a = index >> 8
        guard a != 0 else { return 0 }
        let x = min(1, Double(index & 255) / Double(a))
        let y = x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        return Float(y * Double(a))
    }

    /// One lookup per final channel rather than a pow() per sample and pixel.
    private static let display: [Float] = (0..<65536).map { i in
        let x = Double(i) / 65535
        return Float(x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055)
    }

    @inline(__always) private static func encoded(_ x: Float, _ scale: Float) -> Float {
        display[min(65535, max(0, Int(x * scale + 0.5)))]
    }

    /// Grain is a final, monochrome density fluctuation, not image displacement.
    /// Integer addressing means independent workers and non-contiguous frame
    /// requests generate the same field. Triangular distribution, peak ±20%
    /// of display white at full grain in the midtones; reduced in the toe/heel.
    @inline(__always) private static func noise(_ number: UInt32, _ amplitude: Float,
                                               _ b: Float, _ g: Float, _ r: Float) -> Float {
        var n = number
        n ^= n >> 16; n &*= 0x7feb352d
        n ^= n >> 15; n &*= 0x846ca68b; n ^= n >> 16
        let d = Float(Int(n & 65535) - Int(n >> 16)) * (1.0 / 65535.0)
        let y = b * 0.0722 + g * 0.7152 + r * 0.2126
        return d * amplitude * (0.2 + 3.2 * y * (1 - y))
    }

    @inline(__always) private static func byte(_ x: Float, _ alpha: Float) -> UInt8 {
        UInt8(min(alpha, max(0, x * alpha)) + 0.5)
    }

    private static func accumulate(_ bytes: [UInt8], into sums: inout [SIMD4<Float>],
                                   range: Range<Int>, factor: Float) throws {
        let table = linear
        for j in range {
            if j & 0xFFFF == 0 { try Task.checkCancellation() }
            let k = j * 4
            let a = Int(bytes[k+3])
            if a == 0 { continue }
            let base = a << 8
            let pixel = SIMD4<Float>(table[base | Int(bytes[k])], table[base | Int(bytes[k+1])],
                                     table[base | Int(bytes[k+2])], Float(a))
            sums[j] += pixel * factor
        }
    }

    /// Average completed rays in premultiplied linear light, never
    /// average a detached mask separately from the art it clips.
    fileprivate static func average(samples:[Vec2],width:Int,height:Int,
                                    render:(Vec2) throws -> [UInt8]) throws -> [UInt8] {
        let n = width*height
        var sums = [SIMD4<Float>](repeating:.zero,count:n)
        for tap in samples {
            try Task.checkCancellation()
            let bytes = try render(tap)
            guard bytes.count == n*4 else { throw Problem.frame }
            try accumulate(bytes,into:&sums,range:0..<n,factor:1)
        }
        let count = Float(samples.count)
        var out = [UInt8](repeating:0,count:n*4)
        for j in sums.indices {
            if j & 0xFFFF == 0 { try Task.checkCancellation() }
            let p = sums[j]
            guard p.w > 0 else { continue }
            let a = (p.w/count).rounded(), scale = 65535/p.w, k = j*4
            out[k] = byte(encoded(p.x,scale),a)
            out[k+1] = byte(encoded(p.y,scale),a)
            out[k+2] = byte(encoded(p.z,scale),a)
            out[k+3] = UInt8(a)
        }
        try Task.checkCancellation()
        return out
    }

    static func render(project: Project, time: Double, width: Int, height: Int,
                       sample: Sample) throws -> [UInt8] {
        if CompositeMaskGraph.usesSampledPupil(project), project.camera.exposure?.active == true {
            throw ProjectedPupil.Problem.shutterBackend
        }
        return try integrated(project:project,time:time,width:width,height:height,pupil:[nil]) { p,t,w,h,_ in
            try sample(p,t,w,h)
        }
    }

    /// A single accumulator for the correlated joint shutter/pupil schedule.
    /// Do not first quantize each time's pupil average to BGRA8.
    fileprivate static func integrated(project:Project,time:Double,width:Int,height:Int,pupil:[Vec2?],
                                       sample:(Project,Double,Int,Int,Vec2?) throws -> [UInt8]) throws -> [UInt8] {
        try Task.checkCancellation()
        func poseFrame(_ p:Project,_ t:Double) throws -> [UInt8] {
            if let only = pupil.first, pupil.count == 1 { return try sample(p,t,width,height,only) }
            return try average(samples:pupil.compactMap{$0},width:width,height:height) { tap in
                try sample(p,t,width,height,tap)
            }
        }
        guard let recipe = project.camera.exposure else { return try poseFrame(project,time) }
        try recipe.validate()
        guard recipe.active else { return try poseFrame(project,time) }
        try FilmExposure.checkRenderSurface(in:project,width:width,height:height)
        let clock = try schedule(project: project, time: time, recipe: recipe)
        let stamps = clock.raw.map { clock.clipped($0) }
        let n = width * height
        guard let frame = UInt64(exactly: (time * project.frameRate).rounded()) else {
            throw Problem.time
        }
        let seed = UInt32(recipe.seed) &* 0x9e3779b1 ^ UInt32(truncatingIfNeeded: frame) &* 0x85ebca77
                    ^ UInt32(truncatingIfNeeded: frame >> 32) &* 0xc2b2ae3d
        let amplitude = Float(recipe.grain) * 0.2
        var clean = project
        clean.camera.exposure = nil // guard against recursive or duplicate application
        clean.camera.exposureFrameTime = nil // only this output frame can author a local hold
        // With the shutter closed there is nothing to integrate. Add grain
        // directly in the one source buffer instead of allocating a float
        // accumulator (~126.6 MiB at 3840×2160) and a second output buffer.
        if recipe.angle == 0 {
            var pixels = try poseFrame(clean,stamps[0])
            guard pixels.count == n * 4 else { throw Problem.frame }
            for j in 0..<n {
                if j & 0xFFFF == 0 { try Task.checkCancellation() }
                let k = j * 4, a = Float(pixels[k+3])
                if a == 0 {
                    pixels[k] = 0; pixels[k+1] = 0; pixels[k+2] = 0
                    continue
                }
                let b = min(1, Float(pixels[k]) / a)
                let g = min(1, Float(pixels[k+1]) / a)
                let r = min(1, Float(pixels[k+2]) / a)
                let delta = noise(seed &+ UInt32(j), amplitude, b, g, r)
                pixels[k] = byte(b + delta, a); pixels[k+1] = byte(g + delta, a)
                pixels[k+2] = byte(r + delta, a)
            }
            try Task.checkCancellation()
            return pixels
        }

        // One accumulator plus one transient sample. No frame history or
        // dependence on render order. Coalesce identical boundary timestamps.
        var sums = [SIMD4<Float>](repeating: .zero, count: n)
        if clean.layers.contains(where: { $0.holdLocalShutter == true || $0.holdOpacityShutter == true }) {
            clean.camera.exposureFrameTime = min(time, project.duration.nextDown)
        }
        if let readout = recipe.readout, readout != 0, height > 1 {
            try rolling(clock, seconds: readout / project.frameRate, height: height) { t, weights in
                for tap in pupil {
                    try Task.checkCancellation()
                    let bytes = try sample(clean,t,width,height,tap)
                    guard bytes.count == n*4 else { throw Problem.frame }
                    for row in weights.indices where weights[row] > 0 {
                        try accumulate(bytes,into:&sums,range:row*width..<(row+1)*width,factor:weights[row])
                    }
                }
            }
        } else {
            var index = 0
            while index < stamps.count {
                try Task.checkCancellation()
                let t = stamps[index]
                var end = index + 1
                while end < stamps.count, stamps[end] == t { end += 1 }
                for tap in pupil {
                    try Task.checkCancellation()
                    let bytes = try sample(clean,t,width,height,tap)
                    guard bytes.count == n*4 else { throw Problem.frame }
                    try accumulate(bytes,into:&sums,range:0..<n,factor:Float(end-index))
                }
                index = end
            }
        }
        var out = [UInt8](repeating: 0, count: n * 4)
        let count = Float(stamps.count*pupil.count)
        for j in sums.indices {
            if j & 0xFFFF == 0 { try Task.checkCancellation() }
            let p = sums[j]
            if p.w <= 0 { continue }
            let scale = 65535 / p.w
            let b = encoded(p.x, scale), g = encoded(p.y, scale), r = encoded(p.z, scale)
            let delta = amplitude > 0 ? noise(seed &+ UInt32(j), amplitude, b, g, r) : 0
            let a = (p.w / count).rounded()
            let k = j * 4
            out[k] = byte(b + delta, a); out[k+1] = byte(g + delta, a)
            out[k+2] = byte(r + delta, a); out[k+3] = UInt8(a)
        }
        try Task.checkCancellation()
        return out
    }
}


extension ProjectedPupil {
    /// Each callback must rebuild all projected masks for this precise tap
    /// and eye, with no second post-clip blur and no per-tap output publication.
    static func render(_ project:Project,time:Double,width:Int,height:Int,
                       sample:(Vec2?) throws -> [UInt8]) throws -> [UInt8] {
        guard CompositeMaskGraph.usesSampledPupil(project) else { return try sample(nil) }
        guard project.camera.exposure?.active != true else { throw Problem.shutterBackend }
        return try renderTemporal(project,time:time,width:width,height:height) { _,_,_,_,tap in
            try sample(tap)
        }
    }

    typealias Ray = (Project,Double,Int,Int,Vec2) throws -> [UInt8]
    static func renderTemporal(_ project:Project,time:Double,width:Int,height:Int,sample:Ray) throws -> [UInt8] {
        try check(project,width:width,height:height)
        guard time.isFinite, time >= 0, time <= project.duration,
              let iris = project.camera.multiplane?.photoDefocus?.iris
        else { throw Problem.ray }
        // At the exact fade-out endpoint the normal renderer already uses
        // the chosen frame time. Consumers that require t<duration clamp
        // consistently at their existing entry point.
        return try FilmExposureRenderer.integrated(project:project,time:time,width:width,height:height,
                                                    pupil:iris.footprint().taps.map(Optional.some)) { p,t,w,h,tap in
            guard let tap else { throw Problem.shutterBackend }
            return try sample(p,t,w,h,tap)
        }
    }
}
