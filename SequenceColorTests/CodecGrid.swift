import Foundation

extension SequenceChecks {
    static func verifyCodecGrid(_ ordinary: ExportOptions, pixels: [UInt8], width: Int, height: Int, out: URL) throws {
        func save(_ data: Data, _ name: String) throws { try data.write(to: out.appendingPathComponent(name)) }
        for codec in EXRCompression.allCases {
            let prompt = "导出 EXR ACEScg 32位 " + codec.rawValue
            guard let request = StudioSequence.plan(prompt)?.actions.first else { fatalError(prompt) }
            check(request.switchTo == codec.rawValue && request.hint == "float32" && request.target == "acescg", prompt)
            check(StudioSequence.matches(request, request), "same typed codec")
            var unsafe = request; unsafe.switchTo = codec == .b44 ? "piz" : "b44"
            check(!StudioSequence.matches(unsafe, request), "can't replace user codec")
            unsafe.switchTo = "../unknown"
            check(!StudioSequence.valid(unsafe), "no output path")
            if codec == .zip || codec == .none { continue }
            for color in SequenceColor.exrChoices {
                for full in [false, true] {
                    var recipe = ordinary
                    recipe.sequenceColor = color; recipe.exrCompression = codec; recipe.exrFloat32 = full
                    let name = "\(color.rawValue)-\(full)-\(codec.rawValue)"
                    let data = try EXRImage.encode(bgra: pixels, width: width, height: height, options: recipe)
                    try save(data, name + ".exr")
                    let decoded = try EXRImage.decode(data)
                    check(decoded.color == color && decoded.width == width && decoded.height == height, name)
                    if codec == .piz || codec == .zips || (codec == .pxr24 && !full) || (codec == .b44 && full) {
                        recipe.exrCompression = .none
                        let original = try EXRImage.encode(bgra: pixels, width: width, height: height, options: recipe)
                        check(try EXRImage.decode(original).rgba == decoded.rgba, "lossless " + name)
                    }
                    rejects("truncated " + name) { try EXRImage.decode(data.dropLast()) }
                    let single = try EXRImage.encode(bgra: [77,8,91,128], width: 1, height: 1, options: recipe)
                    check(try EXRImage.decode(single).rgba[3] == 128, "single sample")
                }
            }
        }
        for color in SequenceColor.pngChoices {
            let data = try SequencePNG.encode(bgra: pixels, width: width, height: height, color: color, sixteen: true)
            check(data[24] == 16 && data[25] == 6, "16-bit RGBA")
            try save(data, color.rawValue + "-16.png")
        }
        check(StudioSequence.plan("导出 PNG Display P3 16位")?.actions.first?.hint == "png16", "png16")
        for command in ["导出 EXR PIZ ZIP", "导出 EXR 32位 16位", "导出 PNG B44", "导出 PNG P3 16位 8位", "不要导出 EXR PIZ", "导出 EXR PIZ /tmp/a"] {
            check(StudioSequence.plan(command)?.actions.isEmpty == true, "refused: " + command)
        }
        // Ensure PIZ actually compresses across odd dimensions, a partial
        // last chunk, and all-zero channels (implicit zero rank).
        let w = 257, h = 73
        for full in [false,true] {
            var recipe = ordinary
            recipe.exrFloat32 = full
            recipe.exrCompression = .piz
            var grid = [UInt8](repeating: 0, count: w * h * 4)
            for i in 0..<(w * h) {
                grid[i * 4] = UInt8(i % w / 16)
                grid[i * 4 + 2] = UInt8(i / w)
                grid[i * 4 + 3] = 255
            }
            let block = try EXRImage.encode(bgra: grid, width: w, height: h, options: recipe)
            check(block.count < w * h * (full ? 16 : 8) / 2, "PIZ must not use only raw fallback")
            try save(block, "grid-\(full)-piz.exr")
            let result = try EXRImage.decode(block)
            check(result.rgba.suffix(4).elementsEqual([72,0,16,255]), "PIZ odd row and odd column")
        }
        let empty = [UInt8](repeating: 0, count: 128 * 32 * 8)
        let packed = try EXRScanline.pack(empty, codec: .piz, width: 128, lines: 32, sampleBytes: 2)
        check(packed.count < 512, "PIZ constant block")
        check(try EXRScanline.unpack(packed, codec: .piz, width: 128, lines: 32, widths: [2,2,2,2]) == empty, "PIZ zero ranks")
        for n in [0,3,11,22,packed.count - 1] {
            rejects("PIZ short stream") {
                try EXRScanline.unpack(Array(packed.prefix(n)), codec: .piz, width: 128, lines: 32, widths: [2,2,2,2])
            }
        }
        // Wide lifting basis (all 65,536 ranks) independent of availability
        // of finite HALF bit patterns. Exercise raw codec, not image semantics.
        var wide = [UInt8]()
        for i in 0..<65536 { wide += [UInt8(i & 255), UInt8(i >> 8)] }
        let zip = try EXRPiz.pack(wide, width: 512, lines: 32, widths: [2,2,2,2])
        check(try EXRPiz.unpack(zip, width: 512, lines: 32, widths: [2,2,2,2]) == wide, "PIZ full word range")
        print("PASS mixed-depth compression grid, typed recipe guardrails, raw fallback, odd dimensions, 65,536-rank wavelet")
    }
}
