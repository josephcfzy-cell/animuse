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
    /// Evaluate width and sRGB color at cumulative distances between anchors.
    /// Consecutive subpaths have no measurable connecting edge.
    static func pressure(_ id:UUID,shape:Int,widths:[Double],colors:[String],in p:inout Project) throws -> Int {
        guard let i = p.layerIndex(id), let art = p.layers[i].art, art.shapes.indices.contains(shape),
              (2...32).contains(widths.count), widths.allSatisfy({ (0...512).contains($0) }),
              colors.count == 2, colors.allSatisfy(VectorBrush.colorIsValid),
              let a = Int(colors[0].dropFirst(),radix:16), let b = Int(colors[1].dropFirst(),radix:16)
        else { throw VectorBrush.Problem.parameters }
        let path = art.shapes[shape].commands
        var pairs = [(Int,Double)](), length = 0.0
        var last:Vec2?
        for (k,cmd) in path.enumerated() {
            guard let q = cmd.endPoint else { last = nil; continue }
            if case .move = cmd { last = nil }
            if let last { length += q.distance(to:last) }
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
