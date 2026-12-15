import Foundation

@main struct SequenceChecks {
    static var n = 0
    static func check(_ value: Bool, _ message: String) {
        n += 1
        precondition(value, "FAILED: " + message)
    }
    static func rejects<T>(_ message: String, _ body: () throws -> T) {
        do { _ = try body(); fatalError("Expected rejection: " + message) }
        catch { n += 1 }
    }

    static func source(width: Int, height: Int) -> [UInt8] {
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let a = ((x * 19 + y * 7) & 255)
                pixels += [UInt8((a * x + 15) / 30), UInt8((a * y + 17) / 34), UInt8(a), UInt8(a)]
            }
        }
        // Exact primaries, translucent and transparent, first and last scanlines.
        pixels.replaceSubrange(0..<20, with: [0,0,0,0, 0,0,255,255, 0,255,0,255, 255,0,0,255, 32,64,128,128])
        pixels.replaceSubrange((pixels.count-4)..<pixels.count, with: [5, 10, 15, 30])
        return pixels
    }

    @MainActor static func main() async throws {
        verifySequenceGrammar()
        let out = ProjectStore.exportsDirectory
        func file(_ name: String) -> URL { out.appendingPathComponent(name) }
        let width = 31, height = 35
        let pixels = source(width: width, height: height)
        try Data(pixels).write(to: file("readback.bgra"))
        let ordinary = try ExportOptions.sequenceRecipe(format: "EXR", fps: 24)
        check(ordinary.format == .exrSequence && ordinary.exrZIP && !ordinary.exrFloat32 && !ordinary.includeAudio, "safe defaults")
        check(try ExportOptions.sequenceRecipe(format: "openexr", color: "ACEScg", fps: 30).sequenceColor == .linearACEScg, "aliases")
        for (format,color) in [("png","acescg"), ("exr","untagged"), ("exr","bogus"), ("png","gamma"), ("../../","srgb")] {
            rejects("bad color or format") { try ExportOptions.sequenceRecipe(format: format, color: color, fps: 24) }
        }
        rejects("NaN scale") { try ExportOptions.sequenceRecipe(format: "exr", fps: 24, scale: .nan) }
        check(try ExportOptions.sequenceRecipe(format: "png", fps: 90).fps == 90, "high-rate PNG")
        check(try ExportOptions.sequenceRecipe(format: "exr", fps: 120).fps == 120, "high-rate EXR")
        rejects("bad fps") { try ExportOptions.sequenceRecipe(format: "png", fps: 121) }
        rejects("oversized dimensions") { try SequencePixels.validate(width: Int.max, height: Int.max) }
        rejects("bad raster") { try EXRImage.encode(bgra: [], width: 2, height: 1, options: ordinary) }
        #if arch(arm64) || os(Linux)
        for bits in UInt16.min...UInt16.max {
            let reference = Float16(bitPattern: bits)
            let actual = EXRImage.halfValue(bits)
            if reference.isNaN { precondition(actual.isNaN) }
            else { precondition(actual.bitPattern == Float(reference).bitPattern && EXRImage.halfBits(actual) == bits) }
        }
        for i in 0..<100_000 {
            let x = Float(i) / 100_000
            precondition(EXRImage.halfBits(x) == Float16(x).bitPattern)
        }
        print("PASS IEEE half: 65,536 input patterns, 100,000 float→half comparisons")
        #endif
        var fixture = Data()
        for color in SequenceColor.exrChoices {
            for full in [false,true] {
                for zip in [false,true] {
                    var recipe = ordinary
                    recipe.sequenceColor = color
                    recipe.exrFloat32 = full
                    recipe.exrZIP = zip
                    let data = try EXRImage.encode(bgra: pixels, width: width, height: height, options: recipe)
                    let name = "\(color.rawValue)-\(full)-\(zip).exr"
                    try data.write(to: file(name))
                    let decoded = try EXRImage.decode(data)
                    check(decoded.width == width && decoded.height == height && decoded.color == color, "profile and crop \(name)")
                    check(decoded.rgba[4..<16].elementsEqual([255,0,0,255, 0,255,0,255, 0,0,255,255])
                          || !full, "primary channels \(name)")
                    let alphaErrors = stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] != decoded.rgba[$0] }
                    check(alphaErrors.isEmpty, "alpha round trip \(name)")
                    if color == .linearSRGB, full, zip { fixture = data }
                }
            }
        }
        try verifyCodecGrid(ordinary, pixels: pixels, width: width, height: height, out: out)
        try verifyBackplate(ordinary, out: out)
        let tiny = try EXRImage.encode(bgra: [1,2,3,255], width: 1, height: 1, options: ordinary)
        check(try EXRImage.decode(tiny).rgba == [3,2,1,255], "ZIP raw fallback")
        for color in SequenceColor.pngChoices {
            let png = try SequencePNG.encode(bgra: pixels, width: width, height: height, color: color)
            try png.write(to: file(color.rawValue + ".png"))
            check(png.prefix(8).elementsEqual([137,80,78,71,13,10,26,10]), "PNG signature")
        }
        for n in [0, 1, 7, 9, 22, 128, 256, fixture.count - 1] {
            rejects("truncation \(n)") { try EXRImage.decode(fixture.prefix(n)) }
        }
        var bad = fixture; bad[4] = 3
        rejects("bad version") { try EXRImage.decode(bad) }
        bad = fixture; bad[5] = 2
        rejects("tiles") { try EXRImage.decode(bad) }
        bad = fixture; bad[fixture.count - 1] ^= 0x80
        rejects("bad compressed bytes") { try EXRImage.decode(bad) }
        bad = fixture
        let colorid = Data("lin_rec709_display".utf8)
        bad.replaceSubrange(bad.range(of:colorid)!, with: Data("lin_p3d65_display".utf8) + [0])
        rejects("bad color metadata") { try EXRImage.decode(bad) }
        let noise = (0..<40).map { UInt8($0 * 3) }
        let compressed = try SequenceDeflate.pack(noise)
        rejects("inflation limit") { try SequenceDeflate.unpack(compressed, expected: 30) }
        check(try SequenceDeflate.unpack(compressed, expected: 40) == noise, "RFC1950 round trip")
        for index in 0..<min(512, fixture.count) {
            var altered = fixture; altered[index] ^= UInt8(truncatingIfNeeded: index * 31 + 1)
            _ = try? EXRImage.decode(altered)
        }

        if FileManager.default.fileExists(atPath: file("external-zip.exr").path) {
            for source in ["zip", "zips", "none", "piz", "pxr24", "b44"] {
                let plate = try EXRImage.decode(Data(contentsOf: file("external-\(source).exr")))
                check(plate.width == 21 && plate.height == 19, "external dimensions")
                check(plate.rgba.prefix(4).elementsEqual([255,188,0,255]) && plate.clipped, "external samples and gamut warning")
                check(plate.rgba.suffix(4).elementsEqual([0,188,255,255]), "external final row")
            }
            for source in ["nan", "malformed", "chromaticity"] {
                rejects("unsupported external source \(source)") {
                    try EXRImage.decode(Data(contentsOf: file("external-\(source).exr")))
                }
            }
        }

        let vm = AppModel()
        var project = Project(name: "Color")
        project.canvasWidth = 64; project.canvasHeight = 64
        project.duration = 0.25; project.fps = 24
        project.transparentBackground = false
        project.backgroundGradient = .night
        let layer = Layer(name: "red", kind: .vector)
        project.layers = [layer]
        let on = try project.addLayerComp(name: "../A/演员")
        project.layers[0].visible = false
        try project.addLayerComp(name: "B")
        vm.project = project; vm.documentName = project.name
        var o = try ExportOptions.sequenceRecipe(format: "exr", color: "acescg", split: true, fps: 24)
        o.sequenceFrames = 2..<5
        vm.startExport(options: o)
        await vm.exportTask?.value
        guard let bundle = vm.exportResult else { fatalError(vm.toast) }
        let entries = try ZipReader.read(Data(contentsOf: bundle))
        check(entries.count == 6, "two passes of 3 frames")
        check(entries.map(\.name) == ["01-A演员","02-B"].flatMap { p in (2..<5).map { "\(p)/frame_0000\($0).exr" } }, "absolute labels")
        for (i,entry) in entries.enumerated() {
            let frame = try EXRImage.decode(entry.data)
            check(frame.width == 64 && frame.color == .linearACEScg && frame.rgba[0] == (i < 3 ? 255 : 0), "worker snapshot")
            check(abs(Int(frame.rgba[2]) - (2 + i % 3)) <= 1, "actual source time")
        }
        check(vm.project == project && vm.revision == 0, "render preserves document")
        var png = try ExportOptions.sequenceRecipe(format: "png", color: "p3", fps: 24)
        png.sequenceFrames = 3..<4
        vm.startExport(options: png, layerCompID: on)
        await vm.exportTask?.value
        guard let single = vm.exportResult else { fatalError(vm.toast) }
        let images = try ZipReader.read(Data(contentsOf: single))
        check(images.count == 1 && images[0].name == "frame_00003.png", "single pass output")
        check(images[0].data.range(of: Data("iCCP".utf8)) != nil, "tagged PNG")
        vm.startExport(options: o, layerCompID: on)
        check(vm.exportTask == nil && vm.exportResult == single, "reject mixed pass selection")
        var still = try ExportOptions.sequenceRecipe(format: "png", color: "srgb", fps: 24)
        still.singlePNG = true
        still.sequenceFrames = 3..<4
        vm.startExport(options: still)
        await vm.exportTask?.value
        guard let rawPNG = vm.exportResult else { fatalError(vm.toast) }
        let direct = try Data(contentsOf: rawPNG)
        check(rawPNG.pathExtension == "png", "single still is not a ZIP")
        check(direct.prefix(8).elementsEqual([137,80,78,71,13,10,26,10]), "PNG file signature")
        let exact = try SequencePNG.encode(bgra: Array(repeating: [UInt8(3),0,0,255], count: 64*64).flatMap { $0 },
                                          width: 64, height: 64, color: .linearSRGB)
        check(direct == exact && vm.project == project, "single-frame time and no project mutation")
        still.sequenceFrames = 3..<5
        rejects("single still needs exactly one frame") { try still.validateSequence() }
        var broken = o; broken.sequenceFrames = 3..<8
        let partial = file("unpublished.zip")
        rejects("invalid range") {
            try SequenceArchive.write(project: project, options: broken, width: 31, height: 35, frames: 6, to: partial,
                prepare: { _ in fatalError() }, render: { _,_ in [] }, progress: { _ in })
        }
        var raw = ordinary; raw.exrZIP = false
        rejects("ZIP32 budget") {
            try SequenceArchive.write(project: project, options: raw, width: 1920, height: 1080, frames: 360, to: partial,
                prepare: { _ in fatalError() }, render: { _,_ in [] }, progress: { _ in })
        }
        var canceled = ordinary; canceled.sequenceTransparent = false
        rejects("cancelled second frame") {
            try SequenceArchive.write(project: project, options: canceled, width: width, height: height, frames: 2, to: partial,
                prepare: { pass in check(!pass.transparentBackground && pass.backgroundGradient == .night, "retain canvas") },
                render: { _,t in if t > 0 { throw CancellationError() }; return pixels }, progress: { _ in })
        }
        check(!FileManager.default.fileExists(atPath: partial.path), "no failed archive")
        check(try !FileManager.default.contentsOfDirectory(atPath: out.path).contains(where: { $0.hasPrefix(".animuse-comps") }), "no staging archive")
        let exrURL = file("linearSRGB-true-true.exr")
        await vm.importEXR(from: exrURL)
        check(vm.project.assets.count == 1 && vm.project.layers.count == 2, "actual import button handler: " + vm.toast)
        guard let asset = vm.project.assets.last else { fatalError() }
        let embedded = Data(base64Encoded: asset.pngBase64)!
        check(embedded.range(of: Data("sRGB".utf8)) != nil, "SDR proxy tagged")
        try embedded.write(to: file("proxy.png"))
        let after = vm.project
        vm.undo(); check(vm.project == project, "import undo")
        vm.redo(); check(vm.project == after, "import redo")
        let reopened = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(vm.project))
        try ProjectFile.validate(reopened)
        check(reopened == after, "proxy serialization")
        await vm.importEXR(from: file("linearP3.png"))
        check(vm.project == after, "bad EXR leaves editor unchanged")
        print("PASS SequenceColor: \(n) checks; UI controller snapshots, 60 real EXR + 6 PNG encodings, ZIP frames, proxy, undo. Deterministic BGRA8 receiver, not Metal.")
    }
}
