#if canImport(TrackingPNGHost) && !canImport(ImageIO)
import Foundation
import TrackingPNGHost

/// Deliberately narrow host adapter for real, 8-bit, filter-0 gray PNG test
/// assets. NOT shipped in Animuse; iOS uses ImageIO including normal PNG filters.
enum MotionTrackingHostPNG {
    static func decode(_ data: Data) throws -> TrackingFrame {
        let bad = MotionTracking.Problem.image
        func word(_ n: Int) -> Int { data[n..<(n+4)].reduce(0) { $0 * 256 + Int($1) } }
        let w = word(16), h = word(20)
        guard w <= TrackingFrame.analysisSide, h <= TrackingFrame.analysisSide,
              data[24] == 8, data[25] == 0, data[28] == 0 else { throw bad }
        var compressed = Data(), p = 8, ended = false
        while p + 12 <= data.count {
            let n = word(p), stop = p+8+n
            guard stop + 4 <= data.count, Int(ZipCRC32.checksum(Data(data[(p+4)..<stop]))) == word(stop) else { throw bad }
            let chunk = String(decoding: data[(p+4)..<(p+8)], as: UTF8.self)
            if chunk == "IDAT" { compressed.append(data[(p+8)..<stop]) }
            if chunk == "IEND" { ended = true; break }
            p = stop+4
        }
        guard ended, !compressed.isEmpty else { throw bad }
        var pixels = [UInt8](repeating: 0, count: (w+1)*h), n = uLongf(pixels.count)
        let status = compressed.withUnsafeBytes { buf in
            uncompress(&pixels, &n, buf.bindMemory(to: Bytef.self).baseAddress, uLong(compressed.count))
        }
        guard status == Z_OK, n == pixels.count else { throw bad }
        var rows = [UInt8]()
        for y in 0..<h {
            let r = y*(w+1)
            guard pixels[r] == 0 else { throw bad }
            rows.append(contentsOf: pixels[(r+1)..<(r+1+w)])
        }
        return try TrackingFrame(width: w, height: h, bytes: rows)
    }
}
#endif
