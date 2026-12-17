import Foundation

/// A source-frame delivery, not a Photoshop timeline. The app supplies its
/// Metal plate reader. The portable verifier supplies its SVG/Cairo reader.
/// Both receive the *whole* pose so switching, masks, rigs and cameras still
/// know about siblings. Only the last draw step isolates one leaf.
enum PSDSequence {
    enum Problem: LocalizedError {
        case dimensions, layers, pixels, budget, range, destination, compositedMatte, legacyPointColors, planeTravel
        var errorDescription: String? {
            switch self {
            case .planeTravel: return "图层纵深移动会改变前后顺序，固定层序 PSD 不支持。请改用原生视频或 PNG 序列。"
            case .dimensions: return "分层 PSD 需整数画布，最多 16777216 像素。"
            case .layers: return "请检查图层、素材、分组及名称。分层 PSD 最多 4096 条记录，组深最多 64 层。"
            case .pixels: return "分层 PSD 读取像素失败，没有保留不完整文件。"
            case .budget: return "分层数据超过单帧 96 MiB 或 ZIP32 限制。请缩小画布、减少帧数或改用 8 位。"
            case .range: return "请用从 0 开始的工程帧号，包含首尾。序列最多 65535 帧。"
            case .destination: return "PSD 导出位置不可用，或目标文件已存在。"
            case .compositedMatte: return "分层 PSD 尚不能保持跨组的合成蒙版依赖。请选择 PNG 序列或透明视频，不会生成不完整的 PSD。"
            case .legacyPointColors: return "这个点色填充使用节点帧或骨骼。请用「当前帧」或「范围」分层 PSD 以保留真实姿势，不会用原稿姿势替代。"
            }
        }
    }
    typealias Reader = (Project, Double, UUID?) throws -> [UInt8]
    private static let budget = 96 * 1024 * 1024

    static func requireIndependentPlates(_ project: Project) throws {
        guard !project.layers.contains(where:{ $0.planeTravel != nil }) else { throw Problem.planeTravel }
        guard try CompositeMaskGraph.plan(project).order.isEmpty else { throw Problem.compositedMatte }
    }

    static func requireLegacyPointColors(_ p:Project) throws {
        guard !p.layers.contains(where:{ $0.art?.hasPointColors == true && ($0.hasPointKeys || !$0.boundBoneIDs.isEmpty) })
        else { throw Problem.legacyPointColors }
    }

    /// Pixel planes have predictable linear storage. Reject a range whose
    /// merged previews alone cannot fit before rendering or touching disk.
    static func validate(_ p: Project, range: Range<Int>, archive: Bool, depth: Int) throws {
        try requireIndependentPlates(p)
        guard FrameClock.editingRates.contains(p.fps), let count = p.frameClock.count(seconds: p.duration),
              !range.isEmpty, range.lowerBound >= 0, range.upperBound <= min(count, Int(Int32.max)),
              archive ? range.count <= 65535 : range.count == 1 else { throw Problem.range }
        guard let w = Int(exactly: p.canvasWidth), let h = Int(exactly: p.canvasHeight),
              (1...16384).contains(w), (1...16384).contains(h), w*h <= 16_777_216,
              depth == 8 || depth == 16 else { throw Problem.dimensions }
        let merged = w*h * (depth/2)
        guard merged < budget, range.count <= Int(UInt32.max) / merged else { throw Problem.budget }
        guard p.layers.count <= 4096, Set(p.layers.map(\.id)).count == p.layers.count,
              p.layers.contains(where: \.isRenderable),
              p.layers.allSatisfy({ $0.name.utf16.count <= 1024 && !$0.name.utf8.contains(0) }) else {
            throw Problem.layers
        }
    }

    /// Build a stable bottom-to-top stack ONCE, including inactive switch
    /// branches. Split interleaved pass-through folders into contiguous runs
    /// to avoid silently reordering the artwork. Photoshop's section-end
    /// record precedes its children on disk; the folder follows its children.
    private struct Entry {
        var source: Layer
        var marker: PSDWriter.Section?
        var id: UInt32
    }
    private static func stack(_ project: Project) throws -> [Entry] {
        let index = Dictionary(uniqueKeysWithValues: project.layers.map { ($0.id,$0) })
        var entries = [Entry](), open = [Layer](), used = Set<UInt32>()
        func record(_ layer: Layer, _ marker: PSDWriter.Section?) throws {
            guard entries.count < 4096 else { throw Problem.layers }
            // Never use Swift's randomized hashValue or the layer's name.
            let suffix = marker == .sectionEnd ? "/end" : (marker == nil ? "" : "/folder")
            let hash = (layer.id.uuidString + suffix).utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            var id = hash & 0x7fff_ffff
            while id == 0 || !used.insert(id).inserted { id = (id + 1) & 0x7fff_ffff }
            entries.append(Entry(source: layer, marker: marker, id: id))
        }
        let leaves = project.renderOrder
        guard leaves.count == project.layers.filter(\.isRenderable).count else { throw Problem.layers }
        for leaf in leaves {
            var path = [Layer](), parent = leaf.parentID, seen = Set([leaf.id])
            while let id = parent {
                guard let layer = index[id], seen.insert(id).inserted, path.count < 64,
                      !layer.isRenderable else { throw Problem.layers }
                path.append(layer)
                parent = layer.parentID
            }
            path.reverse()
            var same = 0
            while same < min(open.count,path.count), open[same].id == path[same].id { same += 1 }
            while open.count > same { try record(open.removeLast(), .folderOpen) }
            for folder in path.dropFirst(same) {
                try record(folder, .sectionEnd)
                open.append(folder)
            }
            try record(leaf, nil)
        }
        while let folder = open.popLast() { try record(folder, .folderOpen) }
        return entries
    }

    private static func blend(_ mode: BlendMode?) -> String {
        switch mode ?? .normal {
        case .normal: return "norm"
        case .multiply: return "mul "
        case .screen: return "scrn"
        case .add: return "lddg"
        case .darken: return "dark"
        case .lighten: return "lite"
        case .overlay: return "over"
        case .hardLight: return "hLit"
        case .softLight: return "sLit"
        case .colorDodge: return "div "
        case .colorBurn: return "idiv"
        case .difference: return "diff"
        case .exclusion: return "smud"
        case .hue: return "hue "
        case .saturation: return "sat "
        case .color: return "colr"
        case .luminosity: return "lum "
        }
    }

    /// Crop before retaining the pixels. A blank/offstage frame still has
    /// its original ID with one transparent pixel; it never leaks hidden art.
    private static func crop(_ src: [UInt8], width w: Int, height h: Int,
                             plate: inout PSDWriter.Layer, room: Int) throws {
        guard src.count == w*h*4 else { throw Problem.pixels }
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        for y in 0..<h {
            if y % 128 == 0 { try Task.checkCancellation() }
            let row = y*w*4
            var a = 0, b = w-1
            while a < w, src[row + a*4 + 3] == 0 { a += 1 }
            if a == w { continue }
            while b > a, src[row + b*4 + 3] == 0 { b -= 1 }
            x0 = min(x0,a); x1 = max(x1,b); y0 = min(y0,y); y1 = y
        }
        guard x1 >= x0 else { return }
        plate.width = x1-x0+1; plate.height = y1-y0+1
        plate.left = x0; plate.top = y0
        let pixels = plate.width * plate.height
        guard pixels <= room else { throw Problem.budget }
        var rgba = [UInt8](repeating: 0, count: pixels*4)
        for y in y0...y1 {
            if y % 128 == 0 { try Task.checkCancellation() }
            var j = (y-y0)*plate.width*4
            for x in x0...x1 {
                let i = (y*w+x)*4, a = Int(src[i+3])
                if a > 0 {
                    for k in 0..<3 {
                        rgba[j+k] = UInt8(min(255,(Int(src[i+2-k])*255+a/2)/a))
                    }
                    rgba[j+3] = UInt8(a)
                }
                j += 4
            }
        }
        plate.rgba = rgba
    }

    private static func frame(_ p: Project, time: Double, depth: Int, entries: [Entry],
                              render: Reader) throws -> Data {
        let w = Int(p.canvasWidth), h = Int(p.canvasHeight), pose = Pose(project:p,time:time)
        var room = budget / (depth / 2) - w*h
        var layers = [PSDWriter.Layer]()
        for entry in entries {
            try Task.checkCancellation()
            let l = entry.source
            let visible = PSDLayerVisibility.isVisible(l,in:pose)
            var plate = PSDWriter.Layer(name: l.name.isEmpty ? "未命名图层" : l.name,
                width: 1, height: 1, left: 0, top: 0, visible: visible,
                rgba: [0,0,0,0], section: entry.marker)
            plate.layerID = entry.id
            if entry.marker == nil {
                plate.blendKey = blend(l.blendMode)
                if visible && pose.isVisible(l) {
                    try crop(render(p,time,l.id), width:w,height:h,plate:&plate,room:room)
                }
                room -= plate.width * plate.height
                guard room >= 0 else { throw Problem.budget }
            } else if entry.marker == .folderOpen {
                plate.blendKey = l.isolatedGroup == true ? blend(l.blendMode) : "pass"
                if l.isolatedGroup == true { plate.opacity = UInt8((pose.compositeOpacity(l)*255).rounded()) }
            }
            layers.append(plate)
        }
        try Task.checkCancellation()
        let merged = try render(p,time,nil)
        guard merged.count == w*h*4 else { throw Problem.pixels }
        let data = PSDWriter.write(layers:layers,canvas:(w,h),depth:depth,mergedBGRA:merged)
        guard data.count <= budget else { throw Problem.budget }
        try Task.checkCancellation()
        return data
    }

    @discardableResult
    static func write(project: Project, range: Range<Int>, archive: Bool, depth: Int, to url: URL,
                      prepare: (Project) throws -> Void, render: Reader,
                      progress: (Double) -> Void) throws -> Int {
        try Task.checkCancellation()
        try validate(project,range:range,archive:archive,depth:depth)
        guard url.isFileURL, url.pathExtension.lowercased() == (archive ? "zip" : "psd"),
              !FileManager.default.fileExists(atPath:url.path) else { throw Problem.destination }
        var p = project
        p.transparentBackground = true; p.backgroundGradient = nil
        // Film grain would add a new opaque noise layer to every isolated pass.
        p.camera.exposure = nil
        let entries = try stack(p)
        if archive {
            return try LayerCompArchive.writeFrames(project:p,range:range,split:false,exr:false,
                to:url,fileExtension:"psd",prepare:prepare,encode:{ pass, time in
                    try frame(pass,time:time,depth:depth,entries:entries,render:render)
                },progress:progress)
        }
        try prepare(p)
        let data = try frame(p,time:p.frameClock.seconds(range.lowerBound),depth:depth,entries:entries,render:render)
        let path = url.deletingLastPathComponent().appendingPathComponent(".animuse-psd-\(UUID()).tmp")
        defer { try? FileManager.default.removeItem(at:path) }
        try data.write(to:path,options:.withoutOverwriting)
        try Task.checkCancellation()
        try FileManager.default.moveItem(at:path,to:url)
        progress(1)
        return 1
    }
}

extension ExportOptions {
    /// Both native controls and chat freeze exactly the same source frames.
    static func layeredPSD(project p: Project, scope: String, first: Int = 0, last: Int = 0,
                           playhead: Double, deep: Bool) throws -> ExportOptions {
        var options = ExportOptions()
        options.format = .psd; options.fps = p.fps; options.includeAudio = false
        options.psd16 = deep; options.psdTime = playhead
        guard FrameClock.editingRates.contains(p.fps), let count = p.frameClock.count(seconds:p.duration),
              count <= Int(Int32.max) else { throw PSDSequence.Problem.range }
        let range: Range<Int>
        switch scope {
        case "":
            try PSDSequence.requireIndependentPlates(p)
            try PSDSequence.requireLegacyPointColors(p)
            return options
        case "current":
            guard playhead.isFinite, playhead >= 0, playhead <= p.duration else { throw PSDSequence.Problem.range }
            let frame = min(count-1,Int(floor(playhead*p.frameRate+1e-7)))
            range = frame..<(frame+1)
        case "frame", "range":
            guard first >= 0, last >= first, last < count else { throw PSDSequence.Problem.range }
            range = first..<(last+1)
        case "sequence": range = 0..<count
        default: throw PSDSequence.Problem.range
        }
        options.psdFrames = range
        options.psdArchive = scope == "range" || scope == "sequence"
        try PSDSequence.validate(p,range:range,archive:options.psdArchive,depth:deep ? 16 : 8)
        return options
    }
}
