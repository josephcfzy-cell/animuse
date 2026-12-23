import Foundation
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO
#elseif canImport(zlib)
import zlib
#endif

extension MeshStage.Surface {
    /// ImageIO rasterizes truncated or CRC-damaged PNGs into partial images and reports
    /// `.statusComplete` for them. Walk the container first, so the Apple host refuses what
    /// the portable one refuses: every chunk intact and IEND closing the file.
    private static func intactContainer(_ data: Data) -> Bool {
        func word(_ i: Int) -> Int { data[i..<(i+4)].reduce(0) { $0*256 + Int($1) } }
        var cursor = 8, hasImage = false
        while cursor + 12 <= data.count {
            let stop = cursor + 8 + word(cursor)
            guard stop + 4 <= data.count,
                  Int(ZipCRC32.checksum(Data(data[(cursor+4)..<stop]))) == word(stop) else { return false }
            let kind = String(decoding: data[(cursor+4)..<(cursor+8)], as: UTF8.self)
            if kind == "IDAT" { hasImage = true }
            cursor = stop + 4
            if kind == "IEND" { return word(cursor - 12) == 0 && cursor == data.count && hasImage }
        }
        return false
    }

    /// Snapshot a bounded embedded PNG only. Never look up linked media or
    /// resolve an OBJ material path. Saving the working raster keeps rebakes
    /// deterministic even if the image layer is removed from the document.
    static func snapshot(_ id: UUID, in p: Project) throws -> Self {
        guard let layer = p.layer(id), layer.kind == .image, let key = layer.assetID,
              let asset = p.assets.first(where: { $0.id == key }),
              asset.pngBase64.utf8.count <= 16_777_216,
              let data = Data(base64Encoded: asset.pngBase64), data.count >= 33,
              data.starts(with: [137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82])
        else { throw MeshStage.Failure.surface }
        func dimension(_ i: Int) -> Int { data[i..<(i+4)].reduce(0) { $0*256 + Int($1) } }
        let width = dimension(16), height = dimension(20)
        guard (1...4096).contains(width), (1...4096).contains(height), width*height <= 8_388_608 else {
            throw MeshStage.Failure.surface
        }
        #if canImport(CoreGraphics) && canImport(ImageIO)
        guard intactContainer(data) else { throw MeshStage.Failure.surface }
        let settings: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceShouldCacheImmediately: true,
                                         kCGImageSourceThumbnailMaxPixelSize: min(512,max(width,height))]
        guard let decoder = CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetStatus(decoder) == .statusComplete, CGImageSourceGetCount(decoder) == 1,
              let cg = CGImageSourceCreateThumbnailAtIndex(decoder,0,settings as CFDictionary),
              (1...512).contains(cg.width), (1...512).contains(cg.height),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw MeshStage.Failure.surface }
        let w = cg.width, h = cg.height
        var bytes = Data(count: w*h*4)
        try bytes.withUnsafeMutableBytes { ptr in
            let bitmap = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard let ctx = CGContext(data: ptr.baseAddress,width: w,height: h,bitsPerComponent: 8,
                                      bytesPerRow: w*4,space: space,bitmapInfo: bitmap) else {
                throw MeshStage.Failure.surface
            }
            ctx.draw(cg,in: CGRect(x: 0,y: 0,width: CGFloat(w),height: CGFloat(h)))
        }
        return Self(width: w,height: h,rgba: bytes)
        #elseif canImport(zlib)
        // Portable editor/test host: accept the exact non-interlaced RGBA8
        // layout written by SequencePNG or the one-frame APNG fallback.
        let bad = MeshStage.Failure.surface
        guard width <= 512, height <= 512,
              data[24...28].elementsEqual([8,6,0,0,0]) else { throw bad }
        var cursor = 8, payload = Data(), ended = false
        while cursor + 12 <= data.count {
            try Task.checkCancellation()
            let length = dimension(cursor), stop = cursor + 8 + length
            guard stop+4 <= data.count,
                  Int(ZipCRC32.checksum(Data(data[(cursor+4)..<stop]))) == dimension(stop) else { throw bad }
            let kind = String(decoding: data[(cursor+4)..<(cursor+8)],as: UTF8.self)
            switch kind {
            case "IHDR": guard cursor == 8 else { throw bad }
            case "acTL": guard length == 8, dimension(cursor+8) == 1 else { throw bad }
            case "IDAT": payload.append(data[(cursor+8)..<stop])
            case "IEND": guard length == 0, stop+4 == data.count else { throw bad }; ended = true
            case "fcTL", "gAMA", "sRGB", "cHRM": break
            default: throw bad
            }
            cursor = stop+4
        }
        guard ended, !payload.isEmpty else { throw bad }
        let stride = width*4
        var raw = [UInt8](repeating: 0,count: (stride+1)*height)
        var size = uLongf(raw.count)
        let status = payload.withUnsafeBytes { ptr in
            uncompress(&raw,&size,ptr.bindMemory(to: Bytef.self).baseAddress,uLong(payload.count))
        }
        guard status == Z_OK, size == raw.count else { throw bad }
        var bytes = Data(capacity: width*height*4)
        for y in 0..<height {
            let line = (stride+1)*y
            guard raw[line] == 2 || raw[line] == 0 else { throw bad }
            if raw[line] == 2 && y > 0 {
                for i in (line+1)...(line+stride) { raw[i] &+= raw[i-stride-1] }
            }
            for i in Swift.stride(from: line+1,through: line+stride,by: 4) {
                let alpha = Int(raw[i+3])
                for j in i...i+2 { bytes.append(UInt8((Int(raw[j])*alpha+127)/255)) }
                bytes.append(UInt8(alpha))
            }
        }
        return Self(width: width,height: height,rgba: bytes)
        #else
        throw MeshStage.Failure.surface
        #endif
    }
}
