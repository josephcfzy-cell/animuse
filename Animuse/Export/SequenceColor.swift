import Foundation
#if canImport(zlib)
import zlib
#elseif canImport(Compression)
import Compression
#endif

/// Input to the sequence writer is the editor's *display-referred*, premultiplied
/// BGRA8 readback. Undo the multiplication before the transfer function. A change
/// of container or primaries cannot recover highlights absent from that texture.
enum SequencePixels {
    typealias RGB = SIMD3<Float>

    static func validate(width: Int, height: Int, bytes: Int? = nil) throws {
        guard (1...16_384).contains(width), (1...16_384).contains(height),
              width * height <= 9_437_184 else {
            throw ExportError.setupFailed("序列单帧超过像素预算（约 940 万像素），请缩小导出尺寸。")
        }
        if let bytes, bytes != width * height * 4 { throw ExportError.renderFailed }
    }

    static func linear(_ x: Float) -> Float {
        x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }

    static func display(_ x: Float) -> Float {
        x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
    }

    /// Index by (alpha * 256 + premultiplied component). Avoid quantizing
    /// unassociated samples to 8-bit again before linear-light conversion.
    private static let linearLUT: [Float] = (0..<65_536).map { i in
        let a = i >> 8
        return a == 0 ? 0 : linear(Float(min(a, i & 255)) / Float(a))
    }

    @inline(__always)
    static func straightLinear(_ bytes: [UInt8], _ i: Int) -> RGB {
        let offset = Int(bytes[i + 3]) << 8
        return RGB(linearLUT[offset + Int(bytes[i + 2])],
                   linearLUT[offset + Int(bytes[i + 1])],
                   linearLUT[offset + Int(bytes[i])])
    }

    @inline(__always)
    static func byte(_ x: Float) -> UInt8 {
        guard x.isFinite else { return 0 }
        return UInt8((max(0, min(1, x)) * 255).rounded())
    }

    @inline(__always)
    static func unpremultiply(_ c: UInt8, _ alpha: UInt8) -> UInt8 {
        alpha == 0 ? 0 : UInt8(min(255, (Int(c) * 255 + Int(alpha) / 2) / Int(alpha)))
    }
}

extension SequenceColor {
    typealias RGB = SIMD3<Float>

    /// Floating-point xy primaries and white, matching the EXR chromaticities
    /// attribute. AP1 uses the ACES white point, *not* D65.
    var chromaticities: [Float] {
        switch self {
        case .linearP3: return [0.68, 0.32, 0.265, 0.69, 0.15, 0.06, 0.3127, 0.329]
        case .linearRec2020: return [0.708, 0.292, 0.170, 0.797, 0.131, 0.046, 0.3127, 0.329]
        case .linearACEScg: return [0.713, 0.293, 0.165, 0.830, 0.128, 0.044, 0.32168, 0.33767]
        default: return [0.64, 0.33, 0.3, 0.6, 0.15, 0.06, 0.3127, 0.329]
        }
    }

    /// M = inverse(target RGB to XYZ) * Bradford(D65 -> target white)
    ///     * linear sRGB to XYZ. Coefficients are column vectors.
    @inline(__always)
    func fromLinearSRGB(_ c: RGB) -> RGB {
        switch self {
        case .linearP3:
            return c.x * RGB(0.82246197, 0.03319420, 0.01708263)
                 + c.y * RGB(0.17753803, 0.96680580, 0.07239744)
                 + c.z * RGB(0, 0, 0.91051993)
        case .linearRec2020:
            return c.x * RGB(0.62740390, 0.06909729, 0.01639144)
                 + c.y * RGB(0.32928304, 0.91954040, 0.08801331)
                 + c.z * RGB(0.04331307, 0.01136232, 0.89559525)
        case .linearACEScg:
            return c.x * RGB(0.61309740, 0.07019372, 0.02061559)
                 + c.y * RGB(0.33952315, 0.91635388, 0.10956977)
                 + c.z * RGB(0.04737945, 0.01345240, 0.86981463)
        case .gammaSRGB:
            return RGB(SequencePixels.display(c.x), SequencePixels.display(c.y), SequencePixels.display(c.z))
        default: return c
        }
    }

    @inline(__always)
    func toLinearSRGB(_ c: RGB) -> RGB {
        switch self {
        case .linearP3:
            return c.x * RGB(1.22494018, -0.04205695, -0.01963755)
                 + c.y * RGB(-0.22494018, 1.04205695, -0.07863605)
                 + c.z * RGB(0, 0, 1.09827360)
        case .linearRec2020:
            return c.x * RGB(1.66049100, -0.12455047, -0.01815076)
                 + c.y * RGB(-0.58764114, 1.13289990, -0.10057890)
                 + c.z * RGB(-0.07284986, -0.00834942, 1.11872966)
        case .linearACEScg:
            return c.x * RGB(1.70505099, -0.13025642, -0.02400336)
                 + c.y * RGB(-0.62179212, 1.14080474, -0.12896898)
                 + c.z * RGB(-0.08325887, -0.01054832, 1.15297233)
        case .gammaSRGB:
            return RGB(SequencePixels.linear(c.x), SequencePixels.linear(c.y), SequencePixels.linear(c.z))
        default: return c
        }
    }
}

/// Both PNG and the ZIP compressor *inside* an EXR expect RFC 1950 streams.
/// The outer archive uses ZIP method 0; it is independent of EXR compression.
enum SequenceDeflate {
    enum Failure: LocalizedError {
        case codec, badStream
        var errorDescription: String? {
            switch self {
            case .codec: return "无法压缩图像数据。"
            case .badStream: return "EXR 图像的压缩数据不完整或校验不通过。"
            }
        }
    }

    static func pack(_ input: [UInt8]) throws -> [UInt8] {
        guard !input.isEmpty else { throw Failure.codec }
        #if canImport(zlib)
        var n = compressBound(uLong(input.count))
        var bytes = [UInt8](repeating: 0, count: Int(n))
        guard compress2(&bytes, &n, input, uLong(input.count), 5) == Z_OK else { throw Failure.codec }
        bytes.removeLast(bytes.count - Int(n))
        return bytes
        #elseif canImport(Compression)
        // Apple's COMPRESSION_ZLIB returns raw DEFLATE (RFC 1951).
        let capacity = input.count + input.count / 10 + 1024
        var compressed = [UInt8](repeating: 0, count: capacity)
        let n = compression_encode_buffer(&compressed, capacity, input, input.count, nil, COMPRESSION_ZLIB)
        guard n > 0 else { throw Failure.codec }
        var out: [UInt8] = [0x78, 0x01]
        out.append(contentsOf: compressed.prefix(n))
        out.append(contentsOf: adler(input))
        return out
        #else
        throw Failure.codec
        #endif
    }

    static func unpack(_ input: [UInt8], expected: Int, maximum:Int = 4_194_304) throws -> [UInt8] {
        guard input.count > 6, expected > 0, expected <= maximum, maximum <= 80*1024*1024 else { throw Failure.badStream }
        // One extra byte detects overlong streams even on APIs that return the
        // buffer size without signaling that additional data would be decoded.
        let cap = expected + 1
        var result = [UInt8](repeating: 0, count: cap)
        #if canImport(zlib)
        var count = uLong(cap)
        guard uncompress(&result, &count, input, uLong(input.count)) == Z_OK,
              count == expected else { throw Failure.badStream }
        result.removeLast()
        return result
        #elseif canImport(Compression)
        guard input[0] & 15 == 8, input[0] >> 4 <= 7, input[1] & 32 == 0,
              (Int(input[0]) * 256 + Int(input[1])) % 31 == 0 else { throw Failure.badStream }
        let count = input.withUnsafeBufferPointer { source in
            compression_decode_buffer(&result, cap, source.baseAddress!.advanced(by: 2),
                                      source.count - 6, nil, COMPRESSION_ZLIB)
        }
        guard count == expected else { throw Failure.badStream }
        result.removeLast()
        guard input.suffix(4).elementsEqual(adler(result)) else { throw Failure.badStream }
        return result
        #else
        throw Failure.codec
        #endif
    }

    private static func adler(_ bytes: [UInt8]) -> [UInt8] {
        var a = 1, b = 0
        for x in bytes { a = (a + Int(x)) % 65521; b = (b + a) % 65521 }
        return [UInt8(b >> 8), UInt8(b & 255), UInt8(a >> 8), UInt8(a & 255)]
    }
}
