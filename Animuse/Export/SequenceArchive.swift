import Foundation

/// The iOS worker and host tests share this exact sequence pipeline. The only
/// platform-specific dependency is the readback closure supplying BGRA8 bytes.
enum SequenceArchive {
    static func write(project: Project, options: ExportOptions, width: Int, height: Int,
                      frames: Int, to url: URL,
                      prepare: (Project) throws -> Void,
                      render: (Project, Double) throws -> [UInt8],
                      progress: (Double) -> Void) throws -> Int {
        try options.validateSequence(readyToRender: true)
        try SequencePixels.validate(width: width, height: height)
        guard frames > 0, frames <= Int(Int32.max) else { throw LayerCompArchive.Problem.frameBudget }
        let range = options.sequenceFrames ?? (0..<frames)
        guard range.lowerBound >= 0, range.upperBound <= frames, !range.isEmpty else {
            throw ExportError.setupFailed("帧范围超出当前动画，请重新选择。")
        }
        let exr = options.format == .exrSequence
        var input = project
        input.fps = options.fps
        if options.sequenceTransparent || options.splitLayerComps {
            input.transparentBackground = true
            input.backgroundGradient = nil
        }
        if options.singlePNG {
            try Task.checkCancellation()
            try prepare(input)
            let time = input.frameClock.seconds(range.lowerBound)
            let pixels = try render(input, time)
            try Task.checkCancellation()
            let png = try SequencePNG.encode(bgra: pixels, width: width, height: height, color: options.sequenceColor, sixteen: options.png16)
            try Task.checkCancellation()
            try png.write(to: url, options: .atomic)
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: url)
                throw CancellationError()
            }
            progress(1)
            return 1
        }
        if exr && options.uncompressedEXR {
            let count = Double(range.count) * Double(options.splitLayerComps ? input.layerCompList.count : 1)
            let rawBytes = Double(width * height) * (options.exrFloat32 ? 16 : 8)
            if count * rawBytes >= Double(UInt32.max) {
                throw ExportError.setupFailed("未压缩 EXR 已超 ZIP32 容量，请缩小帧范围或开启 EXR 内部压缩。")
            }
        }
        // Snapshot one user-selected file once for the entire render. The
        // original is neither changed nor embedded in the project or AI logs.
        let plate: EXRImage.Backplate?
        if let url = options.exrBackplateURL {
            try Task.checkCancellation()
            plate = try EXRImage.backplate(EXRPlate.loadBytes(url), width: width, height: height, color: options.sequenceColor)
        } else { plate = nil }
        return try LayerCompArchive.writeFrames(project: input, range: range, split: options.splitLayerComps,
            exr: exr, to: url, prepare: prepare, encode: { pass, time in
                let pixels = try render(pass, time)
                try Task.checkCancellation()
                if exr { return try EXRImage.encode(bgra: pixels, width: width, height: height, options: options, clock:pass.frameClock, plate:plate) }
                return try SequencePNG.encode(bgra: pixels, width: width, height: height, color: options.sequenceColor, sixteen: options.png16)
            }, progress: progress)
    }
}
