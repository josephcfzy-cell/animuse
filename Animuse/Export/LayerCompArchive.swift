import Foundation

/// Write one view or split saved passes into a PNG / EXR archive without applying
/// them to the open document. The worker provides encoded data one frame
/// at a time. Partial archives never become shareable results.
enum LayerCompArchive {
    enum Problem: LocalizedError {
        case empty, frameBudget, destination
        var errorDescription: String? {
            switch self {
            case .empty: return "请先在「图层组合」中保存至少一个组合。"
            case .frameBudget: return "同一压缩包不能超过 65535 张图像，请降低帧率或分别导出。"
            case .destination: return "导出位置无效或文件已存在。"
            }
        }
    }

    /// No path separators, dots, controls or unbounded user strings. Prefixing
    /// each pass with its position avoids collisions after sanitization.
    static func safeLabel(_ name: String) -> String {
        let safe = String(String.UnicodeScalarView(name.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_"
        }.prefix(32)))
        return safe.isEmpty ? "comp" : safe
    }

    static func write(project: Project, frames: Int, to url: URL,
                      prepare: (Project) throws -> Void,
                      png: (Project, Double) throws -> Data,
                      progress: (Double) -> Void) throws -> Int {
        try writeFrames(project: project, range: 0..<max(0, frames), split: true, exr: false, to: url,
                        prepare: prepare, encode: png, progress: progress)
    }

    static func writeFrames(project: Project, range: Range<Int>, split: Bool, exr: Bool, to url: URL,
                            fileExtension: String? = nil, asDirectory: Bool = false,
                            prepare: (Project) throws -> Void,
                            encode: (Project, Double) throws -> Data,
                            progress: (Double) -> Void) throws -> Int {
        try Task.checkCancellation()
        let ext = fileExtension ?? (exr ? "exr" : "png")
        guard ["png", "exr", "svg", "tiff", "tga", "bmp", "jpg", "psd"].contains(ext) else { throw Problem.destination }
        let comps = project.layerCompList
        let passes = split ? comps.count : 1
        guard passes > 0 else { throw Problem.empty }
        guard range.lowerBound >= 0, !range.isEmpty, project.fps > 0, range.upperBound <= Int(Int32.max),
              range.count <= (asDirectory ? 1_000_000 : Int(UInt16.max)) / passes else { throw Problem.frameBudget }
        if split {
            let live = Set(project.layers.map(\.id))
            guard comps.allSatisfy({ !live.isDisjoint(with: $0.visibility.keys) }) else { throw LayerCompError.noLayers }
        }
        let fm = FileManager.default
        guard url.isFileURL, !fm.fileExists(atPath: url.path) else { throw Problem.destination }
        let path = url.deletingLastPathComponent().appendingPathComponent(".animuse-comps-\(UUID().uuidString).tmp")
        defer { try? fm.removeItem(at: path) }
        let zip: ZipWriter?
        if asDirectory {
            try fm.createDirectory(at: path, withIntermediateDirectories: false)
            zip = nil
        } else { zip = try ZipWriter(url: path) }
        // Fixed DOS epoch for reproducible standalone renders. Existing PNG
        // and EXR jobs keep the writer's previous wall-clock behavior.
        let fixedDate = Calendar(identifier: .gregorian).date(from: DateComponents(year: 1980, month: 1, day: 1))
        let digits = fileExtension == nil ? 5 : max(5, String(range.upperBound - 1).count)
        let total = range.count * passes
        var done = 0
        for index in 0..<passes {
            try Task.checkCancellation()
            var pass = project
            var prefix = ""
            if split {
                let comp = comps[index]
                pass = try project.layerCompSnapshot(id: comp.id)
                pass.transparentBackground = true
                pass.backgroundGradient = nil
                prefix = String(format: "%02d-", index + 1) + safeLabel(comp.name) + "/"
            }
            if asDirectory && !prefix.isEmpty {
                try fm.createDirectory(at: path.appendingPathComponent(prefix, isDirectory: true), withIntermediateDirectories: false)
            }
            try prepare(pass)
            for frame in range {
                try Task.checkCancellation()
                let bytes = try encode(pass, project.frameClock.seconds(frame))
                guard !bytes.isEmpty else { throw ZipWriter.ZipError.writeFailed }
                try Task.checkCancellation()
                let number = String(frame)
                let name = prefix + "frame_" + String(repeating: "0", count: max(0, digits - number.count)) + number + "." + ext
                if let zip { try zip.add(name: name, data: bytes, date: fileExtension == nil ? Date() : (fixedDate ?? Date())) }
                else { try bytes.write(to: path.appendingPathComponent(name), options: .withoutOverwriting) }
                done += 1
                progress(Double(done) / Double(total))
            }
        }
        try zip?.finish()
        try Task.checkCancellation()
        try fm.moveItem(at: path, to: url)
        return done
    }
}
