import Foundation

extension SequenceChecks {
    static func verifyBackplate(_ ordinary: ExportOptions, out: URL) throws {
        func file(_ name: String) -> URL { out.appendingPathComponent(name) }
        let command = "导出 EXR PIZ 32位 叠加浮点底片"
        guard let request = StudioSequence.plan(command)?.actions.first else { fatalError(command) }
        check(request.side == "backplate" && request.switchTo == "piz" && request.hint == "float32", command)
        var altered = request; altered.side = ""
        check(!StudioSequence.matches(altered, request), "cannot lose plate")
        check(!StudioSequence.matches(request, altered), "cannot add plate")
        altered = request; altered.color = "file:///tmp/secret"
        check(!StudioSequence.valid(altered), "no hidden path")
        for input in ["导出 PNG 浮点底片", "导出 EXR gamma 浮点底片", "导出 EXR 浮点底片 ../../private.exr"] {
            check(StudioSequence.plan(input)?.actions.isEmpty == true, "refused: " + input)
        }
        var o = ordinary
        o.requiresEXRBackplate = true
        o.exrFloat32 = true
        o.exrCompression = .piz
        rejects("missing plate") { try o.validateSequence(readyToRender: true) }
        o.exrBackplateURL = URL(string: "https://example.invalid/private.exr")
        rejects("no external model URL") { try o.validateSequence(readyToRender: true) }
        o.exrBackplateURL = file("external-scene.exr")
        var bad = o; bad.sequenceTransparent = false
        rejects("foreground cannot flatten plate") { try bad.validateSequence() }
        bad = o; bad.sequenceColor = .gammaSRGB
        rejects("nonlinear output") { try bad.validateSequence() }
        let w = 113, h = 37
        let light = SIMD4<Float>(4.250013,-0.125009,0.22,0.5)
        let plate = EXRImage.Backplate(width: w, height: h, color: .linearSRGB,
                                      pixels: Array(repeating: light, count: w*h), sceneReferred: true)
        let transparent = [UInt8](repeating: 0, count: w*h*4)
        let raw = try EXRImage.encode(bgra: transparent, width: w, height: h, options: o, plate: plate)
        let unpacked = try EXRImage.backplate(raw, width: w, height: h, color: .linearSRGB)
        check(unpacked.pixels == plate.pixels && unpacked.sceneReferred, "FLOAT does not quantize to SDR")
        rejects("no implicit scale") { try EXRImage.backplate(raw, width: w+1, height: h, color: .linearSRGB) }
        let tooBright = EXRImage.Backplate(width: 1, height: 1, color: .linearSRGB,
                                           pixels: [SIMD4<Float>(80000,0,0,1)], sceneReferred: true)
        bad = o; bad.exrFloat32 = false
        rejects("HALF overflow") { try EXRImage.encode(bgra: [0,0,0,0], width: 1, height: 1, options: bad, plate: tooBright) }
        var p = Project(name: "Plate")
        try p.setFrameRate(numerator: 24000, denominator: 1001)
        p.duration = p.frameClock.seconds(3)
        let sourceURL = file("external-scene.exr")
        guard FileManager.default.fileExists(atPath: sourceURL.path) else { return }
        let source = try Data(contentsOf: sourceURL)
        let destination = file("composite-" + UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: destination) }
        let count = try SequenceArchive.write(project: p, options: o, width: w, height: h, frames: 3, to: destination,
            prepare: { check($0.transparentBackground && $0.backgroundGradient == nil, "foreground only") },
            render: { _, time in
                let index = Int((time * p.frameRate).rounded())
                let rgba: [[UInt8]] = [[0,0,0,0],[32,64,128,128],[0,255,0,255]]
                return Array(repeating: rgba[index], count: w*h).flatMap { $0 }
            }, progress: { _ in })
        check(count == 3, "3 composited frames")
        let entries = try ZipReader.read(Data(contentsOf: destination))
        check(entries.count == 3, "archive frame count")
        for (i,e) in entries.enumerated() {
            try e.data.write(to: file("composite-\(i).exr"))
            let result = try EXRImage.backplate(e.data, width: w, height: h, color: .linearSRGB)
            if i == 0 { check(result.pixels[0] == SIMD4<Float>(2.25,-0.125,0.25,0), "zero-alpha emission") }
            if i == 1 { check(result.pixels.last!.x > 2, "transparent over retains HDR") }
            if i == 2 { check(result.pixels[0] == SIMD4<Float>(0,1,0,1), "opaque foreground") }
        }
        check(try source == Data(contentsOf: sourceURL), "no mutation of plate")
        for color in [SequenceColor.linearP3, .linearRec2020, .linearACEScg] {
            o.sequenceColor = color
            let bg = try EXRImage.backplate(source, width: w, height: h, color: color)
            let result = try EXRImage.encode(bgra: transparent, width: w, height: h, options: o, plate: bg)
            try result.write(to: file("composite-\(color.rawValue).exr"))
        }
        for name in ["piz","pxr24","b44"] {
            let bytes = try Data(contentsOf: file("external-mixed-\(name).exr"))
            let mixed = try EXRImage.backplate(bytes, width: w, height: h, color: .linearSRGB)
            try mixed.pixels.withUnsafeBytes { try Data($0).write(to: file("mixed-\(name).f32")) }
        }
        print("PASS real scene-linear backplate through sequence archive, rational fps, alpha-zero light, HALF overflow & validation")
    }
}
