import Foundation

/// Native and reference renderers share the camera, timing, field weave,
/// layout, channel extraction, TIFF and JPEG/MOV encoders. No image offset is
/// performed here: the renderer gets two independent, fully posed scenes.
enum StereoStandard: String, CaseIterable, Identifiable {
    case project, pal, ntsc, palI, ntscI
    var id: String { rawValue }
    var title: String {
        switch self {
        case .project: return "工程尺寸与帧率"
        case .pal: return "PAL · 576p25"
        case .ntsc: return "NTSC · 480p29.97"
        case .palI: return "PAL · 576i50 上场优先"
        case .ntscI: return "NTSC · 480i59.94 下场优先"
        }
    }
    var palFamily: Bool { self == .pal || self == .palI }
    var interlaced: Bool { self == .palI || self == .ntscI }
    var fieldOrder: String { self == .palI ? "top" : self == .ntscI ? "bottom" : "progressive" }
    var sar: (Int, Int) { self == .project ? (1,1) : palFamily ? (16,15) : (8,9) }
    func rate(_ project: Project) -> (numerator: Int, denominator: Int) {
        if self == .project { return (project.frameClock.numerator, project.frameClock.denominator) }
        return palFamily ? (25,1) : (30_000, 1_001)
    }
}

enum StereoOutput: String, CaseIterable, Identifiable {
    case tiff, mov
    var id: String { rawValue }
    var title: String { self == .tiff ? "TIFF 序列 · ZIP" : "JPEG 视频 · MOV" }
    var suffix: String { self == .tiff ? "zip" : "mov" }
}

struct StereoDelivery {
    typealias Render = (Project, Double, Int, Int) throws -> [UInt8]
    var settings: StereoSettings
    var standard: StereoStandard = .project
    var output: StereoOutput = .tiff
    var scale = 1.0
    var first: Int?
    var last: Int?
    var channels = false
    var transparent = false
    var includeAudio = false

    enum Problem: LocalizedError {
        case layout, pixels, budget, damaged, destination, range, fields, encoding, soundtrack
        var errorDescription: String? {
            switch self {
            case .soundtrack: return "有声立体 MOV 需要已应用的 48 kHz 双声道 PCM16 混音，且选区须与声音重叠。请到混音器应用混音后再导出。"
            case .layout: return "MOV 请选择并排、上下或红青。不支持独立眼文件、透明或拆分通道。"
            case .pixels: return "输出或渲染尺寸过大，请降低分辨率。"
            case .budget: return "图像序列将超过 ZIP32 容量，请缩小范围或改用视频。"
            case .damaged: return "立体渲染读回不完整。"
            case .destination: return "目标文件已存在，或扩展名与输出类型不一致。"
            case .range: return "首末帧必须在输出时间线上，从 0 开始且包含末帧。"
            case .fields: return "隔行图像请使用 TIFF 通道包，JPEG 视频仅支持逐行。"
            case .encoding: return "立体视频写入失败或超出文件容量。"
            }
        }
    }

    struct Plan {
        let range: Range<Int>
        let totalFrames: Int
        let numerator, denominator: Int
        let inputWidth, inputHeight: Int
        let eyeWidth, eyeHeight: Int
        let width, height: Int
        let images: Int
        func seconds(_ frame: Int, half: Bool = false) -> Double {
            (Double(frame) + (half ? 0.5 : 0)) * Double(denominator) / Double(numerator)
        }
    }

    func frameCount(_ project: Project) throws -> Int {
        _ = try FrameDeliveryRecipe.frameCount(project)
        let r = standard.rate(project)
        guard let n = Int(exactly: ceil(project.duration * Double(r.numerator) / Double(r.denominator) - 1e-8)),
              n <= Int(Int32.max) else { throw Problem.range }
        return max(1, n)
    }

    func plan(_ project: Project) throws -> Plan {
        try settings.validate()
        // Stereo creates a depth lens for both eyes even in a flat source.
        // Run the same camera admission before reserving or opening a file.
        let scoped = CompositeMaskGraph.sources(in:project.layers).isEmpty ? nil : try snapshot(project)
        if includeAudio {
            guard output == .mov, project.audio != nil else { throw Problem.soundtrack }
            if let mix = project.audioArrangement, !mix.clips.isEmpty, !mix.isPublished(in:project) {
                throw Problem.soundtrack
            }
        }
        let total = try frameCount(project)
        let low = first ?? 0, high = last ?? (total - 1)
        guard (first == nil) == (last == nil), low >= 0, low <= high, high < total else { throw Problem.range }
        let r = standard.rate(project)
        let count = high - low + 1
        guard [0.5, 0.75, 1.0].contains(scale), standard == .project || scale == 1 else { throw Problem.pixels }
        let w: Int, h: Int, iw: Int, ih: Int
        if standard == .project {
            w = max(1, Int(project.canvasWidth * scale))
            h = max(1, Int(project.canvasHeight * scale))
            iw = w; ih = h
        } else {
            // Square-pixel render with preserve-aspect fit into the 4:3 clean
            // display area, then convert to the 720-sample SD pixel grid.
            w = 720; h = standard.palFamily ? 576 : 480
            let factor = min(Double(standard.palFamily ? 768 : 640) / project.canvasWidth,
                             Double(h) / project.canvasHeight)
            iw = max(1, Int((project.canvasWidth * factor).rounded()))
            ih = max(1, Int((project.canvasHeight * factor).rounded()))
        }
        let width = settings.layout == .sideBySide ? 2*w : w
        let height = settings.layout == .topBottom ? 2*h : h
        guard width <= 16_384, height <= 16_384, width * height <= 9_437_184 else { throw Problem.pixels }
        if let scoped { try ProjectedPupil.check(scoped,width:iw,height:ih) }
        if let scoped, scoped.camera.exposure?.active == true {
            // Retain the delivered first eye while integrating the second.
            // With field weave, the current eye's first field also lives
            // until its half-frame partner has been independently sampled.
            try FilmExposure.checkRenderSurface(in:scoped,width:iw,height:ih,
                retainedEyeBytes:4*w*h*(standard.interlaced ? 2 : 1))
        }
        let images = count * (settings.layout == .pair ? 2 : 1) * (channels ? 5 : 1)
        if output == .mov {
            guard settings.layout != .pair, !transparent, !channels else { throw Problem.layout }
            guard !standard.interlaced else { throw Problem.fields }
            guard count <= 1_000_000, count * r.denominator <= Int(UInt32.max) else { throw Problem.encoding }
        } else {
            let size = UInt64(FrameBitmap.tiffHeaderSize + width * height * 4 + 256)
            guard images < Int(UInt16.max), UInt64(images) * size + 4_096 < UInt64(UInt32.max) else { throw Problem.budget }
        }
        return Plan(range: low..<(high+1), totalFrames: total, numerator: r.numerator, denominator: r.denominator,
                    inputWidth: iw, inputHeight: ih, eyeWidth: w, eyeHeight: h,
                    width: width, height: height, images: images)
    }

    /// Convert fitted anamorphic SD raster with premultiplied interpolation.
    /// Zero matte is transparent for TIFF and black for the movie.
    private func raster(_ raw: [UInt8], _ plan: Plan) throws -> [UInt8] {
        let iw = plan.inputWidth, ih = plan.inputHeight, w = plan.eyeWidth, h = plan.eyeHeight
        guard raw.count == iw * ih * 4 else { throw Problem.damaged }
        if standard == .project { return raw }
        let ratio = Double(standard.sar.0) / Double(standard.sar.1)
        let top = (h - ih) / 2
        var result = [UInt8](repeating: 0, count: 4*w*h)
        for x in 0..<w {
            if x & 31 == 0 { try Task.checkCancellation() }
            let u = (Double(x) + 0.5 - Double(w) / 2) * ratio + Double(iw) / 2
            guard u >= 0, u < Double(iw) else { continue }
            let position = max(0, u - 0.5)
            let a = Int(position), b = min(iw-1, a+1)
            let factor = Int(((position - Double(a)) * 256).rounded())
            for y in 0..<ih {
                let k = ((y+top)*w + x)*4, i = (y*iw+a)*4, j = (y*iw+b)*4
                for c in 0...3 {
                    let value = Int(raw[i+c]) * (256 - factor) + Int(raw[j+c]) * factor
                    result[k+c] = UInt8((value + 128) >> 8)
                }
            }
        }
        return result
    }

    private func eye(_ p:Project,frame:Int,plan:Plan,temporalMatte:Bool,render:Render,
                     pupil:ProjectedPupil.Ray?) throws -> [UInt8] {
        func sample(_ half: Bool) throws -> [UInt8] {
            try Task.checkCancellation()
            let t = min(p.duration.nextDown, plan.seconds(frame, half: half))
            let w = plan.inputWidth, h = plan.inputHeight
            if temporalMatte && CompositeMaskGraph.usesSampledPupil(p) {
                guard let pupil else { throw ProjectedPupil.Problem.shutterBackend }
                return try raster(ProjectedPupil.renderTemporal(p,time:t,width:w,height:h,sample:pupil),plan)
            }
            if temporalMatte {
                // The delivery owns this integration: even a raw-only renderer
                // must receive one correctly registered eye for every ray.
                // Keep the clean snapshot's eye and held frame time. Native
                // and reference callbacks do not integrate a second time.
                return try raster(FilmExposureRenderer.render(project:p,time:t,width:w,height:h,sample:render),plan)
            }
            return try raster(render(p,t,w,h),plan)
        }
        var pixels = try sample(false)
        if standard.interlaced {
            let next = try sample(true)
            let strideBytes = plan.eyeWidth*4
            for y in stride(from: standard == .palI ? 1 : 0, to: plan.eyeHeight, by: 2) {
                let row = (y*strideBytes)..<((y+1)*strideBytes)
                pixels.replaceSubrange(row, with: next[row])
            }
        }
        return pixels
    }

    static func combine(_ left: [UInt8], _ right: [UInt8], width: Int, height: Int,
                        layout: StereoLayout) throws -> [UInt8] {
        guard (1...16_384).contains(width), (1...16_384).contains(height), width*height <= 9_437_184,
              left.count == 4*width*height, right.count == left.count else { throw Problem.damaged }
        switch layout {
        case .pair: throw Problem.layout
        case .sideBySide:
            var output = [UInt8]()
            output.reserveCapacity(2 * left.count)
            for y in 0..<height {
                try Task.checkCancellation()
                let row = (y*width*4)..<((y+1)*width*4)
                output.append(contentsOf: left[row]); output.append(contentsOf: right[row])
            }
            return output
        case .topBottom: return left + right
        case .rows,.columns,.checker:
            var output = left
            for y in 0..<height {
                try Task.checkCancellation()
                for x in 0..<width {
                    let phase = layout == .rows ? y : (layout == .columns ? x : x+y)
                    if phase % 2 == 0 { continue }
                    let i = (y*width+x)*4
                    for c in 0..<4 { output[i+c] = right[i+c] }
                }
            }
            return output
        case .anaglyph:
            var output = right
            for i in stride(from: 0, to: output.count, by: 4) {
                if i & 65535 == 0 { try Task.checkCancellation() }
                // Red from the left, green/blue from the right. Shared matte
                // encloses both premultiplied eyes; no hidden RGB on holes.
                output[i+2] = left[i+2]
                output[i+3] = max(left[i+3], right[i+3])
            }
            return output
        }
    }

    private func monochrome(_ bytes: [UInt8], index: Int) throws -> [UInt8] {
        var mono = [UInt8](repeating: 255, count: bytes.count)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            if i & 65535 == 0 { try Task.checkCancellation() }
            let alpha = Int(bytes[i+3])
            let value = index == 3 ? bytes[i+3] : alpha == 0 ? 0 :
                UInt8(clamping: (Int(bytes[i+index]) * 255 + alpha / 2) / alpha)
            mono[i] = value; mono[i+1] = value; mono[i+2] = value
        }
        return mono
    }

    func snapshot(_ p: Project) throws -> Project {
        var copy = p
        try settings.edit.apply(to: &copy)
        if transparent { copy.transparentBackground = true; copy.backgroundGradient = nil }
        return copy
    }

    /// The full archive is atomically moved only after the last frame and
    /// the index are complete. The temporary file is a sibling on the same volume.
    @discardableResult
    func write(_ project: Project, to url: URL, audioURL: URL? = nil, prepare: (Project) throws -> Void,
               render: Render, progress: (Double) -> Void) throws -> Int {
        try write(project,to:url,audioURL:audioURL,prepare:prepare,render:render,pupil:nil,progress:progress)
    }

    @discardableResult
    func write(_ project:Project,to url:URL,audioURL:URL? = nil,prepare:(Project) throws -> Void,
               render:Render,pupil:ProjectedPupil.Ray?,progress:(Double)->Void) throws -> Int {
        try Task.checkCancellation()
        let plan = try plan(project)
        let fm = FileManager.default
        guard url.isFileURL, url.pathExtension.lowercased() == output.suffix, !fm.fileExists(atPath: url.path) else {
            throw Problem.destination
        }
        let p = try snapshot(project)
        try ProjectFile.validate(p)
        let l = try p.stereoView(.left), r = try p.stereoView(.right)
        let temporalMatte = p.camera.exposure?.active == true &&
            !CompositeMaskGraph.sources(in:p.layers).isEmpty
        if temporalMatte && CompositeMaskGraph.usesSampledPupil(p) && pupil == nil {
            throw ProjectedPupil.Problem.shutterBackend
        }
        // Before preparing Metal, opening the soundtrack or creating a
        // temporary output, validate the first actual eye pair. Later focus
        // and camera keys are checked again in the renderer before allocation.
        if CompositeMaskGraph.mayUseGaussian(p), !CompositeMaskGraph.sources(in:p.layers).isEmpty {
            let graph = try CompositeMaskGraph.plan(p)
            let order = p.renderOrder, spans = try GroupCompositeEdit.spans(p,order:order)
            for eye in [l,r] {
                try Task.checkCancellation()
                let pose = Pose(project:eye,time:min(p.duration.nextDown,plan.seconds(plan.range.lowerBound)))
                guard let depth = pose.depthPlanes else { throw CompositeMaskGraph.Problem.depth }
                let layout = DepthPlanes.Stack(depth:depth,order:order,spans:spans)
                let scale = max(0.01,Double(plan.inputWidth) / p.canvasWidth * pose.camera.zoom)
                let margin = try graph.projectedMargin(depth:depth,layout:layout,
                    eye:eye.camera.multiplane?.stereo,pixelScale:scale)
                try graph.checkSurface(width:plan.inputWidth,height:plan.inputHeight,margin:margin)
            }
        }
        let sound: StereoMovie.Soundtrack?
        if includeAudio {
            guard let audioURL, let track = project.audio,
                  audioURL.lastPathComponent == track.fileName else { throw Problem.soundtrack }
            sound = try StereoMovie.Soundtrack(url:audioURL, plan:plan)
        } else { sound = nil }
        try prepare(p)
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".stereo-\(UUID().uuidString).tmp")
        defer { try? fm.removeItem(at: tmp) }
        let zip = output == .tiff ? try ZipWriter(url: tmp) : nil
        let movie = output == .mov ? try StereoMovie(url: tmp, plan: plan, standard: standard, layout: settings.layout, swapped: settings.swapEyes, soundtrack:sound) : nil
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let fixed = calendar.date(from: DateComponents(year: 1980, month: 1, day: 1)) ?? Date()
        if let zip {
            var manifest: [String: Any] = [
                "version":1, "standard":standard.rawValue, "fieldOrder":standard.fieldOrder,
                "layout":settings.layout.rawValue, "baselineMM":settings.baselineMM,
                "convergenceM":settings.convergenceM, "swapEyes":settings.swapEyes,
                "width":plan.width,"height":plan.height, "pixelAspect":[standard.sar.0,standard.sar.1],
                "fps":[plan.numerator,plan.denominator], "first":plan.range.lowerBound, "last":plan.range.upperBound-1,
                "images":plan.images, "channels":channels, "alpha":"straight", "removeCanvas":transparent
            ]
            if temporalMatte, let exposure = p.camera.exposure {
                var capture:[String:Any] = ["recipe":try JSONSerialization.jsonObject(with:JSONEncoder().encode(exposure)),
                    "space":"per_eye_before_standard_fit_and_layout",
                    "sourceFrameRate":[p.frameClock.numerator,p.frameClock.denominator]]
                if CompositeMaskGraph.usesSampledPupil(p), let iris = p.camera.multiplane?.photoDefocus?.iris {
                    capture["pupilSampling"] = "joint_time_and_pupil_linear_premultiplied"
                    capture["pupilRaysPerPose"] = iris.footprint().taps.count
                }
                manifest["exposure"] = capture
            }
            try zip.add(name: "stereo.json", data: JSONSerialization.data(withJSONObject: manifest,
                          options: [.prettyPrinted, .sortedKeys]), date: fixed)
        }
        var count = 0
        func publish(_ bytes: [UInt8], _ frame: Int, _ folder: String) throws {
            try Task.checkCancellation()
            if let zip {
                func image(_ pixels: [UInt8], sub: String) throws {
                    let data = try FrameBitmap.encode(bgra: pixels, width: plan.width, height: plan.height, format: .tiff)
                    let name = String(format: "frame_%08d.tiff", frame)
                    try zip.add(name: folder + "/" + sub + name, data: data, date: fixed)
                    count += 1
                }
                try image(bytes, sub: "")
                if channels {
                    for (key, index) in [("R",2),("G",1),("B",0),("A",3)] {
                        try image(monochrome(bytes, index: index), sub: key + "/")
                    }
                }
            } else if let movie {
                // The camera provides premultiplied RGB, already composited
                // against black. JPEG normally mattes to white; suppress it.
                var pixels = bytes
                for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
                let jpeg = try FrameBitmap.encode(bgra: pixels, width: plan.width, height: plan.height, format: .jpg, quality: 94)
                try movie.add(jpeg)
                count += 1
            }
        }
        for frame in plan.range {
            let a = try eye(l,frame:frame,plan:plan,temporalMatte:temporalMatte,render:render,pupil:pupil)
            let b = try eye(r,frame:frame,plan:plan,temporalMatte:temporalMatte,render:render,pupil:pupil)
            if settings.layout == .pair {
                try publish(a, frame, "left"); try publish(b, frame, "right")
            } else {
                let combined = try Self.combine(a, b, width: plan.eyeWidth, height: plan.eyeHeight, layout: settings.layout)
                try publish(combined, frame, settings.layout.rawValue)
            }
            progress(Double(frame - plan.range.lowerBound + 1) / Double(plan.range.count))
        }
        try Task.checkCancellation()
        try zip?.finish()
        try movie?.finish()
        try Task.checkCancellation()
        guard count == plan.images else { throw Problem.damaged }
        try fm.moveItem(at: tmp, to: url)
        return count
    }
}
