import Foundation
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

/// One small luminance buffer per exposure. Coordinates address pixel centres;
/// all offsets are measured in the displayed (already orientation-normalised) image.
struct TrackingFrame {
    let width: Int
    let height: Int
    let bytes: [UInt8]
    static let analysisSide = 448

    init(width: Int, height: Int, bytes: [UInt8]) throws {
        guard (24...Self.analysisSide).contains(width), (24...Self.analysisSide).contains(height),
              width * height == bytes.count else { throw MotionTracking.Problem.image }
        self.width = width; self.height = height; self.bytes = bytes
    }

    static func decode(_ encoded: String) throws -> TrackingFrame {
        let data = try pngData(encoded)
        #if canImport(CoreGraphics) && canImport(ImageIO)
        return try autoreleasepool {
            let image = try thumbnail(data)
            let w = image.width, h = image.height
            var pixels = [UInt8](repeating: 0, count: w * h)
            try pixels.withUnsafeMutableBytes { raw in
                guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                              bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
                    throw MotionTracking.Problem.image
                }
                // Both input & output are CGImage row order. A UIKit y-flip here
                // would invert the user's tap and vertical displacement.
                context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
            }
            return try TrackingFrame(width: w, height: h, bytes: pixels)
        }
        #elseif canImport(TrackingPNGHost)
        // Linux QA compiles a separate, test-only zlib shim for PNG fixtures.
        return try MotionTrackingHostPNG.decode(data)
        #else
        throw MotionTracking.Problem.image
        #endif
    }

    static func pngData(_ encoded: String) throws -> Data {
        guard encoded.utf8.count <= 12 * 1024 * 1024, let data = Data(base64Encoded: encoded),
              data.count >= 33, data.starts(with: [137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82]) else {
            throw MotionTracking.Problem.image
        }
        func dimension(_ i: Int) -> Int { data[i..<(i + 4)].reduce(0) { $0 * 256 + Int($1) } }
        let w = dimension(16), h = dimension(20)
        guard (24...4096).contains(w), (24...4096).contains(h), w * h <= 8_388_608 else {
            throw MotionTracking.Problem.image
        }
        return data
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    static func thumbnail(_ data: Data) throws -> CGImage {
        guard data.count >= 24 else { throw MotionTracking.Problem.image }
        let longest = max(data[16..<20].reduce(0) { $0 * 256 + Int($1) },
                          data[20..<24].reduce(0) { $0 * 256 + Int($1) })
        let settings: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceShouldCacheImmediately: true,
                                         kCGImageSourceThumbnailMaxPixelSize: min(longest,analysisSide)]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, settings as CFDictionary),
              (24...analysisSide).contains(cg.width), (24...analysisSide).contains(cg.height) else {
            throw MotionTracking.Problem.image
        }
        return cg
    }
    #endif
}

/// Half-widths in the actual analysis image, not canvas or original movie pixels.
/// "search" bounds candidate centres, not the outer edge of the candidate patch.
/// Manual settings cannot exceed the automatic matcher's previous worst case.
struct TrackingRadii: Equatable, Sendable {
    static let templates = 4...9
    static let searches = 10...24
    let template: Int
    let search: Int

    init?(template: Int, search: Int) {
        guard Self.templates.contains(template), Self.searches.contains(search) else { return nil }
        self.template = template; self.search = search
    }

    init(width: Int, height: Int) {
        template = max(Self.templates.lowerBound, min(Self.templates.upperBound, min(width,height)/12))
        search = max(Self.searches.lowerBound, min(Self.searches.upperBound, max(width,height)/8))
    }

    /// The first-frame overlay and the matcher clip the same square of centres.
    /// Never shrink a requested template or move its centre to accommodate an edge.
    func bounds(x: Int, y: Int, width: Int, height: Int) -> (x:ClosedRange<Int>,y:ClosedRange<Int>)? {
        guard (24...TrackingFrame.analysisSide).contains(width), (24...TrackingFrame.analysisSide).contains(height),
              x >= template, x < width-template, y >= template, y < height-template else { return nil }
        return (max(template,x-search)...min(width-template-1,x+search),
                max(template,y-search)...min(height-template-1,y+search))
    }

    var label: String { "\(template)/\(search)" }
}

/// Translation tracker. Match the *immutable first patch* at every cut so small
/// changes cannot compound into drift. NCC ignores uniform exposure shifts;
/// ambiguity or a bad image always aborts. An opt-in recovery may try a
/// prediction-centred *search*, but this matcher never returns a prediction.
struct MotionMatcher {
    private let w: Int, h: Int, radius: Int
    let radii: TrackingRadii
    private let patch: [Int], sum: Int, norm: Double
    private let seed: Vec2
    private var x: Int, y: Int

    init(frame: TrackingFrame, seed: Vec2, radii requested: TrackingRadii? = nil) throws {
        guard (0...1).contains(seed.x), (0...1).contains(seed.y) else { throw MotionTracking.Problem.seed }
        let w = frame.width, h = frame.height
        let radii = requested ?? TrackingRadii(width:w,height:h)
        let r = radii.template
        let x = Int((seed.x * Double(w)).rounded(.down))
        let y = Int((seed.y * Double(h)).rounded(.down))
        guard radii.bounds(x:x,y:y,width:w,height:h) != nil else { throw MotionTracking.Problem.seed }
        var patch = [Int](), sum = 0, squares = 0
        for j in (y-r)...(y+r) {
            for i in (x-r)...(x+r) {
                let p = Int(frame.bytes[j*w+i])
                patch.append(p); sum += p; squares += p*p
            }
        }
        let n = patch.count
        let norm = sqrt(Double(n * squares - sum * sum))
        guard norm >= 7 * Double(n) else { throw MotionTracking.Problem.flat }
        self.w = w; self.h = h; self.radius = r; self.seed = seed; self.radii = radii
        self.x = x; self.y = y; self.patch = patch; self.sum = sum; self.norm = norm
    }

    mutating func locate(_ frame: TrackingFrame, index: Int, near prediction: Vec2? = nil) throws -> (point: Vec2, score: Double) {
        guard w == frame.width, h == frame.height else { throw MotionTracking.Problem.size }
        var cx = x, cy = y
        if let prediction {
            // The user's touch is subpixel. The template is centred on the
            // *floor* of the original touch, not the rounded image coordinate.
            let dx = ((prediction.x-seed.x) * Double(w)).rounded()
            let dy = ((prediction.y-seed.y) * Double(h)).rounded()
            guard let px = Int(exactly: (seed.x*Double(w)).rounded(.down)+dx),
                  let py = Int(exactly: (seed.y*Double(h)).rounded(.down)+dy),
                  px >= radius, py >= radius, px < w-radius, py < h-radius
            else { throw MotionTracking.Problem.continuity(index) }
            cx = px; cy = py
        }
        guard let region = radii.bounds(x:cx,y:cy,width:w,height:h) else { throw MotionTracking.Problem.continuity(index) }
        let x0 = region.x.lowerBound, x1 = region.x.upperBound
        let y0 = region.y.lowerBound, y1 = region.y.upperBound
        let stride = x1 - x0 + 1, count = patch.count
        var scores = [Double](repeating: -1, count: stride*(y1-y0+1))
        var best = -1.0, bx = x, by = y
        try frame.bytes.withUnsafeBufferPointer { samples in
            try patch.withUnsafeBufferPointer { ref in
                for cy in y0...y1 {
                    try Task.checkCancellation()
                    for cx in x0...x1 {
                        var total = 0, sq = 0, dot = 0, k = 0
                        for j in (cy-radius)...(cy+radius) {
                            let start = j * w + cx - radius
                            for i in start...(start+radius*2) {
                                let v = Int(samples[i])
                                total &+= v; sq &+= v &* v; dot &+= v &* ref[k]; k &+= 1
                            }
                        }
                        let energy = count*sq-total*total
                        guard energy >= 16*count*count else { continue }
                        let corr = Double(count*dot - total*sum) / (norm*sqrt(Double(energy)))
                        scores[(cy-y0)*stride+cx-x0] = corr
                        if corr > best { best = corr; bx = cx; by = cy }
                    }
                }
            }
        }
        guard best >= 0.78 else { throw MotionTracking.Problem.lost(index) }
        for cy in y0...y1 {
            for cx in x0...x1 where abs(cx-bx) > 3 || abs(cy-by) > 3 {
                if scores[(cy-y0)*stride+cx-x0] > best - 0.045 {
                    throw MotionTracking.Problem.ambiguous(index)
                }
            }
        }
        // Quadratic refinement only between measured neighbours; never predict
        // an unseen position beyond the search or the frame boundary.
        let bestIndex = (by-y0)*stride+bx-x0
        func refine(_ step: Int) -> Double {
            guard best < 0.999_999 else { return 0 }
            let lo = scores[bestIndex-step], hi = scores[bestIndex+step]
            let curvature = 2*best-lo-hi
            guard curvature > 1e-7 else { return 0 }
            return min(0.5, max(-0.5, (hi-lo)/(2*curvature)))
        }
        let dx = bx > x0 && bx < x1 ? refine(1) : 0
        let dy = by > y0 && by < y1 ? refine(stride) : 0
        x = bx; y = by
        let originX = (seed.x * Double(w)).rounded(.down), originY = (seed.y * Double(h)).rounded(.down)
        let uv = seed + Vec2((Double(x) + dx - originX) / Double(w), (Double(y) + dy - originY) / Double(h))
        return (uv, min(1, best))
    }
}
