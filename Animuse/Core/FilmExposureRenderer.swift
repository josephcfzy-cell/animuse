import Foundation

/// Offline temporal supersampling. The callback must evaluate the actual pose,
/// camera, occlusion, masks and depth at *each requested second*, and return
/// display-encoded, premultiplied BGRA8. A still image blur is not a substitute.
enum FilmExposureRenderer {
    typealias Problem = FilmExposure.Problem
    typealias Sample = (Project, Double, Int, Int) throws -> [UInt8]

    /// Implicit shots use the same numbered markers written by ShortFilmDirector.
    /// "CUT" / "切镜" may be placed by hand; unrelated markers are not cuts.
    private static func cut(_ text: String) -> Bool {
        let label = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = label.prefix { !$0.isWhitespace && $0 != ":" && $0 != "：" }
        if first.uppercased() == "CUT" || first == "切镜" { return true }
        return label.prefix(2).count == 2 &&
            label.prefix(2).allSatisfy { $0.isASCII && $0.isNumber } &&
            label.dropFirst(2).hasPrefix(" · ")
    }

    /// Midpoint quadrature with equal weights. At a boundary, hold the last
    /// legal time in this shot, never blend two different shots or loop to zero.
    static func times(project p: Project, time t: Double, recipe r: FilmExposure) throws -> [Double] {
        try r.validate()
        guard p.fps > 0, p.duration.isFinite, p.duration > 0, t.isFinite,
              t >= 0, t <= p.duration else { throw Problem.time }
        let centre = min(t, p.duration.nextDown)
        guard r.angle > 0 else { return [centre] }
        var lo = 0.0, hi = p.duration.nextDown
        for m in p.markersList where m.time > 0 && m.time < p.duration && cut(m.name) {
            if m.time <= centre { lo = max(lo, m.time) }
            else { hi = min(hi, m.time.nextDown) }
        }
        let rate = p.frameRate, duration = r.angle / (360 * rate)
        let start = centre + r.phase / rate - duration * 0.5
        return (0..<r.samples).map { i in
            // Stratified inverse CDF. Equal energy per ray integrates the
            // chosen transmission function without biasing color or alpha.
            let u = (Double(i) + 0.5) / Double(r.samples)
            let phase:Double
            switch r.profile {
            case .triangle: phase = u < 0.5 ? sqrt(u/2) : 1-sqrt((1-u)/2)
            case .sine: phase = acos(1-2*u) / Double.pi
            case nil: return max(lo,min(hi,start + (Double(i) + 0.5) * duration / Double(r.samples)))
            }
            return max(lo,min(hi,start + phase*duration))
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

    private static func accumulate(_ bytes: [UInt8], into sums: inout [SIMD4<Float>], repeats: Int) throws {
        let table = linear
        let factor = Float(repeats)
        for j in sums.indices {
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

    static func render(project: Project, time: Double, width: Int, height: Int,
                       sample: Sample) throws -> [UInt8] {
        try Task.checkCancellation()
        guard let recipe = project.camera.exposure else {
            return try sample(project, time, width, height)
        }
        try recipe.validate()
        guard recipe.active else { return try sample(project, time, width, height) }
        guard (1...16_384).contains(width), (1...16_384).contains(height),
              width * height <= FilmExposure.pixelLimit else { throw Problem.budget }
        let stamps = try times(project: project, time: time, recipe: recipe)
        let n = width * height
        guard let frame = UInt64(exactly: (time * project.frameRate).rounded()) else {
            throw Problem.time
        }
        let seed = UInt32(recipe.seed) &* 0x9e3779b1 ^ UInt32(truncatingIfNeeded: frame) &* 0x85ebca77
                    ^ UInt32(truncatingIfNeeded: frame >> 32) &* 0xc2b2ae3d
        let amplitude = Float(recipe.grain) * 0.2
        var clean = project
        clean.camera.exposure = nil // guard against recursive or duplicate application
        // With the shutter closed there is nothing to integrate. Add grain
        // directly in the one source buffer instead of allocating a float
        // accumulator (~126.6 MiB at 3840×2160) and a second output buffer.
        if recipe.angle == 0 {
            var pixels = try sample(clean, stamps[0], width, height)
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
        var index = 0
        while index < stamps.count {
            try Task.checkCancellation()
            let t = stamps[index]
            var end = index + 1
            while end < stamps.count, stamps[end] == t { end += 1 }
            let bytes = try sample(clean, t, width, height)
            guard bytes.count == n * 4 else { throw Problem.frame }
            try accumulate(bytes, into: &sums, repeats: end - index)
            index = end
        }
        var out = [UInt8](repeating: 0, count: n * 4)
        let count = Float(stamps.count)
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
