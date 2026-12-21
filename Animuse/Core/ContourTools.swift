import Foundation

extension PointGroupEdit {
    /// Explicit topology edit. Preserve close commands and split the implicit
    /// closing edge too. Never silently renumber labels, weights or ink stops.
    static func bendLines(_ id:UUID, shape:Int, vertical:Bool, degrees:Double, divisions:Int,
                          in p:inout Project) throws -> Int {
        guard let i = p.layerIndex(id), (2...32).contains(divisions) else { throw Problem.selection }
        let l = p.layers[i]
        guard var art = l.art, art.shapes.indices.contains(shape) else { throw Problem.selection }
        let original = art.shapes[shape]
        guard l.kind == .vector, l.pointAnimation == nil, l.jointPatch == nil,
              l.smartShapes?.isEmpty != false, !l.hasPointRig, l.boundBoneIDs.isEmpty,
              l.weightOverrides?.isEmpty != false, !l.hasCurvers, l.warpCage == nil,
              !art.hasPointLabels, original.ink == nil, original.hiddenAnchors?.isEmpty != false
        else { throw Problem.refinement }
        var output = [PathCommand]()
        var start:Vec2?, prior:Vec2?
        for cmd in original.commands {
            var end:Vec2?
            switch cmd {
            case .move(let v): start = v
            case .line(let v): end = v
            case .close: end = start
            default: break
            }
            if let end, let prior, prior.distance(to:end) > 1e-7 {
                for n in 1..<divisions { output.append(.line(prior.lerp(end,Double(n)/Double(divisions)))) }
            }
            output.append(cmd)
            guard output.count <= 4096 else { throw Problem.precision }
            if case .close = cmd { prior = start } else { prior = cmd.endPoint }
        }
        guard output.count > original.commands.count else { throw Problem.selection }
        art.shapes[shape].commands = output
        art.bounds = VectorArt.computeBounds(art.shapes)
        var draft = p
        draft.layers[i].art = art
        let count = try apply(layerID:id,shape:shape,anchors:[],operation:.arc(vertical:vertical,degrees:degrees),
                              time:0,keyed:false,in:&draft)
        guard count > 0 else { throw Problem.selection }
        try ProjectFile.validate(draft)
        p = draft
        return output.count - original.commands.count
    }
}

enum ContourTools {
    /// A Bézier lies between its chord and its control polygon in arc length.
    /// Refine both bounds together, including cusps and closed-return cubics.
    /// Coordinates are in layer space; implicit close has no editable stop.
    static func arcLength(from p: Vec2, command: PathCommand) -> Double {
        func measure(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2, depth: Int) -> Double {
            let chord = a.distance(to: d)
            let polygon = a.distance(to: b) + b.distance(to: c) + c.distance(to: d)
            guard chord.isFinite, polygon.isFinite else { return .nan }
            if polygon - chord <= max(1e-8, polygon * 1e-6) {
                return (polygon + chord) / 2
            }
            // Do not silently use a chord when invalid/hostile geometry
            // prevents the integration from meeting the tolerance.
            guard depth < 16 else { return .nan }
            let ab = a.lerp(b, 0.5), bc = b.lerp(c, 0.5), cd = c.lerp(d, 0.5)
            let abc = ab.lerp(bc, 0.5), bcd = bc.lerp(cd, 0.5)
            let mid = abc.lerp(bcd, 0.5)
            return measure(a, ab, abc, mid, depth: depth + 1) +
                   measure(mid, bcd, cd, d, depth: depth + 1)
        }
        switch command {
        case let .line(q): return p.distance(to: q)
        case let .quad(c, q):
            return measure(p, p.lerp(c, 2.0/3), q.lerp(c, 2.0/3), q, depth: 0)
        case let .cubic(c1, c2, q):
            return measure(p, c1, c2, q, depth: 0)
        case .move, .close: return 0
        }
    }

    /// Evaluate width and sRGB color at cumulative Bézier arc lengths.
    /// Subpaths do not bridge gaps. A closed seam still uses its first stop
    /// on return because `close` has no endpoint slot in the ink schema.
    static func pressure(_ id:UUID,shape:Int,widths:[Double],colors:[String],in p:inout Project) throws -> Int {
        guard let i = p.layerIndex(id), let art = p.layers[i].art, art.shapes.indices.contains(shape),
              (2...32).contains(widths.count), widths.allSatisfy({ (0...512).contains($0) }),
              colors.count == 2, colors.allSatisfy(VectorBrush.colorIsValid),
              let a = Int(colors[0].dropFirst(),radix:16), let b = Int(colors[1].dropFirst(),radix:16)
        else { throw VectorBrush.Problem.parameters }
        let path = art.shapes[shape].commands
        guard path.count <= 512, path.lazy.compactMap(\.endPoint).prefix(257).count <= 256 else {
            throw VectorBrush.Problem.complex
        }
        var pairs = [(Int,Double)](), length = 0.0
        var last:Vec2?
        for (k,cmd) in path.enumerated() {
            guard let q = cmd.endPoint else { last = nil; continue }
            if case .move = cmd { last = nil }
            if let last {
                length += arcLength(from: last, command: cmd)
                guard length.isFinite else { throw VectorBrush.Problem.complex }
            }
            last = q
            pairs.append((k,length))
        }
        guard length.isFinite, length > 1e-6, pairs.count <= 256 else { throw VectorBrush.Problem.complex }
        var layer = p.layers[i]
        for (k,d) in pairs {
            let t = d/length, u = t*Double(widths.count-1)
            let j = min(Int(u),widths.count-2)
            let width = widths[j] + (widths[j+1]-widths[j])*(u-Double(j))
            func channel(_ shift:Int) -> Int {
                let from = Double((a >> shift) & 255), to = Double((b >> shift) & 255)
                return Int((from+(to-from)*t).rounded())
            }
            let hex = String(format:"#%02X%02X%02X",channel(16),channel(8),channel(0))
            try layer.setInkStop(shape:shape,command:k,width:width,hex:hex,time:nil)
        }
        p.layers[i] = layer
        return pairs.count
    }

    /// Four-level coverage from embedded premultiplied pixels. Average each
    /// footprint using an 8x8 sample grid, including sub-8px images.
    static func texture(_ raster:MeshStage.Surface, dark:Bool) throws -> String {
        let w = raster.width, h = raster.height
        guard (1...16384).contains(w), (1...16384).contains(h),
              w*h <= 16_777_216, raster.rgba.count == w*h*4 else { throw VectorBrush.Problem.texture }
        let bytes = [UInt8](raster.rgba)
        var result = ""
        for y in 0..<8 {
            for x in 0..<8 {
                var sum = 0.0
                for j in 0..<8 {
                    for i in 0..<8 {
                        let px = (16*x+2*i+1)*w/128, py = (16*y+2*j+1)*h/128
                        let k = 4*(py*w+px)
                        let alpha = Double(bytes[k+3])
                        let gray = 0.2126*Double(bytes[k]) + 0.7152*Double(bytes[k+1]) + 0.0722*Double(bytes[k+2])
                        sum += dark ? max(0,alpha-gray) : alpha
                    }
                }
                result += String(Int((sum*3/(64*255)).rounded()))
            }
        }
        guard VectorBrush.validTexture(result) else { throw VectorBrush.Problem.texture }
        return result
    }
}

extension ContourTools {
    /// A knot on *each* subpath; the old pressure() endpoint-only operation
    /// keeps its whole-shape sampling and does not rewrite existing projects.
    struct Knot {
        let position:Double
        let width:Double
        let color:String

        static func valid(_ values:[Knot]) -> Bool {
            guard (2...32).contains(values.count), values.first?.position == 0, values.last?.position == 1,
                  zip(values,values.dropFirst()).allSatisfy({ $1.position - $0.position >= 0.0001 })
            else { return false }
            return values.allSatisfy { knot in
                (0...1).contains(knot.position) && (0...512).contains(knot.width) &&
                [7,9].contains(knot.color.utf8.count) && knot.color.first == "#" &&
                knot.color.utf8.dropFirst().allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
            }
        }
    }

    enum KnotError:LocalizedError {
        case seam, path
        var errorDescription:String? {
            switch self {
            case .seam: return "闭合笔触的起点和终点须使用相同笔宽、颜色和透明度。"
            case .path: return "请选有长度的独立轮廓，设 2–32 个有序笔锋点；含新增锚点最多 256 个。"
            }
        }
    }

    /// Curve speed is not uniform: invert arc length, not parameter t.
    /// Work is bounded by 32 subdivisions of the parameter interval per cut.
    private static func parameter(_ cmd:PathCommand, start:Vec2, fraction:Double, length:Double) throws -> Double {
        var lo = 0.0, hi = 1.0
        for _ in 0..<32 {
            let t = (lo+hi)/2
            let prefix:PathCommand
            switch cmd {
            case let .quad(c,q):
                let (a,_) = PointEditing.splitQuad(start,c,q,t)
                prefix = .quad(control:a.0,to:a.1)
            case let .cubic(c1,c2,q):
                let (a,_) = PointEditing.splitCubic(start,c1,c2,q,t)
                prefix = .cubic(c1:a.0,c2:a.1,to:a.2)
            case .line,.close: return fraction
            case .move: throw KnotError.path
            }
            let partial = arcLength(from:start,command:prefix)
            guard partial.isFinite else { throw KnotError.path }
            if partial < fraction*length { lo = t } else { hi = t }
        }
        return (lo+hi)/2
    }

    /// Keep existing anchors as intermediate samples. Insert missing knots,
    /// including those on an implicit close. Use the same split parameters on
    /// all animated poses; existing ink keys and hidden edges are remapped
    /// with the geometry, and inserted anchors inherit rest-arc style samples.
    @discardableResult
    static func pressureKnots(_ id:UUID, shape:Int, knots:[Knot], time:Double?,
                              in project:inout Project) throws -> (anchors:Int,added:Int) {
        guard let index = project.layerIndex(id), let art = project.layers[index].art,
              art.shapes.indices.contains(shape), Knot.valid(knots),
              !project.linkedSceneList.contains(where:{ $0.layers.values.contains(id) }),
              !project.layers[index].tags.contains(where:{ $0.hasPrefix("animuse:linked:") })
        else { throw KnotError.path }
        if let time {
            guard time.isFinite, time >= 0, time < project.duration else { throw VectorPointError.time }
        }
        var layer = project.layers[index]
        let path = art.shapes[shape].commands
        guard (2...512).contains(path.count) else { throw KnotError.path }
        var cuts = [(slot:Int,t:Double)](), samples = [(slot:Int,position:Double)]()
        var slot = 0
        let epsilon = 2e-6
        while slot < path.count {
            guard case .move(let origin) = path[slot] else { throw KnotError.path }
            samples.append((slot+cuts.count,0))
            slot += 1
            var previous = origin, length = 0.0
            var segments = [(slot:Int,start:Vec2,from:Double,to:Double)]()
            while slot < path.count {
                let command = path[slot]
                if case .move = command { break }
                let segment:Double
                if case .close = command {
                    guard knots[0].width == knots.last?.width,
                          HexColor.parse(knots[0].color) == knots.last.map({ HexColor.parse($0.color) })
                    else { throw KnotError.seam }
                    segment = previous.distance(to:origin)
                } else { segment = arcLength(from:previous,command:command) }
                segments.append((slot,previous,length,length+segment))
                length += segment
                slot += 1
                guard let end = command.endPoint else { break }
                previous = end
            }
            guard length.isFinite, length > 1e-6 else { throw KnotError.path }
            for edge in segments {
                let start = edge.from/length, end = edge.to/length
                let command = path[edge.slot]
                for k in knots.dropFirst().dropLast() where k.position > start+epsilon && k.position < end-epsilon {
                    let t = try parameter(command,start:edge.start,fraction:(k.position-start)/(end-start),
                                          length:edge.to-edge.from)
                    samples.append((edge.slot+cuts.count,k.position))
                    cuts.append((edge.slot,t))
                }
                if command.endPoint != nil {
                    let match = knots.first(where:{ abs($0.position-end) <= epsilon })
                    samples.append((edge.slot+cuts.count,match?.position ?? end))
                }
                guard samples.count <= 256 else { throw KnotError.path }
            }
        }
        if !cuts.isEmpty {
            try VectorAuthoring.refineInk(&layer,shape:shape,cuts:cuts,replaceBase:time == nil,in:project)
        }
        for sample in samples {
            let right = knots.indices.dropFirst().first(where:{ knots[$0].position >= sample.position }) ?? knots.count-1
            let a = knots[right-1], b = knots[right]
            let u = (sample.position-a.position)/(b.position-a.position)
            let color = HexColor.mix(a.color,b.color,u)
            let width = a.width + (b.width-a.width)*u
            try layer.setInkStop(shape:shape,command:sample.slot,width:width,hex:color,time:time)
        }
        var candidate = project
        candidate.layers[index] = layer
        try ProjectFile.validate(candidate)
        project = candidate
        return (samples.count,cuts.count)
    }
}
