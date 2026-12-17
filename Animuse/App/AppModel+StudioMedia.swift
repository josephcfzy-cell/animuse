import Foundation
#if canImport(AVFoundation) && canImport(UIKit) && !ANIMUSE_CONTROLLER_HOST
import AVFoundation
import UIKit
#endif

extension StudioMedia {
    // A candidate is not Codable: a provider cannot replay it. The editor
    // commits the inspected value, never a second decode from a mutable URL.
    struct Review {
        let focusKey = UUID()
        fileprivate let ticket: UUID
        fileprivate let original: Project
        fileprivate let playhead: Double
        fileprivate let focus: UUID?
        let previewTime: Double
        let proposed: Project
        let summary: String
        let movieStem: StudioMovie.Stem?
        fileprivate var portableStage: PortableMediaFiles.Stage? = nil
        fileprivate var portableSources: [PortableMediaFiles.Follow] = []
        var affectedMedia: [String] = []
        var archivedMedia: [String] = []
        fileprivate var psdSource: PSDFollow? = nil
        var canFollow: Bool { psdSource != nil || !portableSources.isEmpty }
        var followsPSD: Bool { psdSource != nil }
        var reconnectsPSD: Bool { followsPSD && proposed == original }
    }

    /// A single, user-selected, session-only source. Bound layer IDs and the
    /// import batch UUID survive a reorder; a numeric slot alone does not.
    /// Neither this URL nor the authority to follow it is ever serialized.
    fileprivate struct PSDFollow {
        private let url:URL
        private let batch:UUID
        private let stamps:[UUID:Layer.PSDImportStamp]
        private let version:PortableMediaFiles.Version
        private let digest:MediaIdentity
        let targets:Set<PortableMedia.Target>

        init?(url:URL,source:PortableMediaFiles.Snapshot,batch:UUID,in p:Project) {
            guard url.isFileURL, (url.host ?? "").isEmpty, url.pathExtension.lowercased() == "psd" else { return nil }
            self.url = url; self.batch = batch
            version = source.version; digest = source.stamp
            var ids = [UUID:Layer.PSDImportStamp](), images = Set<PortableMedia.Target>()
            for layer in p.layers where layer.psdBinding?.batch == batch {
                guard let stamp = layer.psdBinding, ids.updateValue(stamp,forKey:layer.id) == nil else { return nil }
                if layer.kind == .image { images.insert(.image(layer.id)) }
            }
            guard !images.isEmpty else { return nil }
            stamps = ids; targets = images
        }

        func poll(_ p:Project,force:Bool) throws -> (PSDFollow,Project?) {
            try Task.checkCancellation()
            var remaining = stamps
            for layer in p.layers where layer.psdBinding?.batch == batch {
                guard let saved = remaining.removeValue(forKey:layer.id), saved == layer.psdBinding else {
                    throw Issue.psdMismatch
                }
            }
            guard remaining.isEmpty, let slot = StudioMedia.psdBatches(in:p).firstIndex(of:batch) else {
                throw Issue.psdMismatch
            }
            if !force, try PortableMediaFiles.version(of:url) == version { return (self,nil) }
            let file = try PortableMediaFiles.snapshot(url,remaining:96*1024*1024)
            var next = p
            if file.stamp != digest {
                do { _ = try StudioMedia.importPSD(file.bytes,into:&next,refresh:slot+1) }
                catch Issue.psdSame { /* author metadata only; retain the new observation */ }
            }
            try Task.checkCancellation()
            guard try PortableMediaFiles.version(of:url) == file.version,
                  let source = PSDFollow(url:url,source:file,batch:batch,in:next), source.targets == targets else {
                throw Issue.psdConflict
            }
            return (source,next == p ? nil : next)
        }
    }

    /// A strict single-image subset, common to the CLI tests and iOS. Keep
    /// profiles and alpha intact; no silent decode of APNG frame zero. Repack
    /// only the IDAT stream (including original row filters), never resample.
    struct PNG {
        let width, height:Int
        let bytes:Data
        let repacked:Data?
        init(_ data:Data, repack:Bool = false) throws {
            guard data.count >= 57, data.count <= 40*1024*1024, data.startIndex == 0,
                  data.starts(with:[137,80,78,71,13,10,26,10]) else { throw Issue.format }
            func be(_ i:Int) -> Int { data[i..<(i+4)].reduce(0) { $0*256 + Int($1) } }
            var cursor = 8, first = 0, end = 0, scan = 0, rows = 0, w = 0
            var chunks = 0, finished = false, stream = [UInt8]()
            while data.count - cursor >= 12 && chunks < 8192 {
                try Task.checkCancellation()
                let size = be(cursor), offset = cursor+8
                guard size <= data.count-offset-4 else { throw Issue.format }
                let kind = String(decoding:data[(cursor+4)..<offset],as:UTF8.self)
                guard ZipCRC32.checksum(Data(data[(cursor+4)..<(offset+size)])) == UInt32(be(offset+size)) else { throw Issue.format }
                if chunks == 0 && kind != "IHDR" { throw Issue.format }
                switch kind {
                case "IHDR":
                    guard chunks == 0, size == 13 else { throw Issue.format }
                    w = be(offset); rows = be(offset+4)
                    try SequencePixels.validate(width:w,height:rows)
                    let depth = Int(data[offset+8])
                    guard let channels = [0:1,2:3,4:2,6:4][Int(data[offset+9])],
                          [8,16].contains(depth), data[offset+10] == 0, data[offset+11] == 0, data[offset+12] == 0
                    else { throw Issue.format }
                    scan = w * channels * (depth / 8) + 1
                case "IDAT":
                    guard first == 0 || cursor == end else { throw Issue.format }
                    if first == 0 { first = cursor }
                    end = offset+size+4
                    stream.append(contentsOf:data[offset..<(offset+size)])
                case "IEND":
                    guard first > 0, size == 0, offset+4 == data.count else { throw Issue.format }
                    finished = true
                case "acTL","fcTL","fdAT": throw Issue.format
                case "PLTE": guard first == 0, (3...768).contains(size), size%3 == 0 else { throw Issue.format }
                default:
                    let tag = data[(cursor+4)..<offset]
                    guard tag.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }),
                          data[cursor+4] & 32 != 0 else { throw Issue.format }
                }
                chunks += 1; cursor = offset+size+4
            }
            guard finished, scan > 0, rows > 0 else { throw Issue.format }
            let pixels = try SequenceDeflate.unpack(stream,expected:scan*rows,maximum:80*1024*1024)
            for y in 0..<rows where pixels[y*scan] > 4 { throw Issue.format }
            width = w; height = rows; bytes = data
            if repack {
                let deflated = try SequenceDeflate.pack(pixels)
                func word(_ x:Int) -> [UInt8] { [24,16,8,0].map { UInt8(truncatingIfNeeded:x >> $0) } }
                let content = Data("IDAT".utf8) + Data(deflated)
                var result = Data(data.prefix(first)); result.append(contentsOf:word(deflated.count))
                result.append(content); result.append(contentsOf:word(Int(ZipCRC32.checksum(content))))
                result.append(data.suffix(from:end))
                // Assert the byte-for-byte invariant before replacing anything.
                let restored = try SequenceDeflate.unpack(deflated,expected:pixels.count,maximum:80*1024*1024)
                guard restored == pixels, result.count < data.count else { throw Issue.benefit }
                repacked = result
            } else { repacked = nil }
        }
    }

    private struct PSDAssembly {
        let batch = UUID()
        let scale:Double
        let origin:Vec2
        let firstOrder:Int
        var assets = [Asset]()
        var layers = [Layer]()
        var folders = [Int:UUID]()
        var index = [UUID:Int]()
        var signatures = Set<MediaIdentity>()
        var unique = true, first:UUID?
        var bytes = 0, masks = 0, disabled = 0, clipping = 0, isolatedPass = 0
        var skipped = 0, proxies = 0, images = 0, effects = 0, vectors = 0, contours = 0

        static let modes:[String:BlendMode] = [
            "norm":.normal,"mul ":.multiply,"scrn":.screen,"lddg":.add,"dark":.darken,
            "lite":.lighten,"over":.overlay,"hLit":.hardLight,"sLit":.softLight,"div ":.colorDodge,
            "idiv":.colorBurn,"diff":.difference,"smud":.exclusion,"hue ":.hue,
            "sat ":.saturation,"colr":.color,"lum ":.luminosity
        ]

        init(_ items:[PSDParser.Layer],in p:Project,registration:Layer.PSDImportStamp.Registration? = nil) throws {
            guard !items.isEmpty, items.count <= 4096, p.maxOrder <= Int.max-100000 else { throw Issue.format }
            var art:Rect?
            for item in items where item.adjustment == nil {
                let r = Rect(minX:Double(item.left),minY:Double(item.top),
                             maxX:Double(item.left+item.width),maxY:Double(item.top+item.height))
                art = art?.union(r) ?? r
            }
            guard let art, !art.isEmpty else { throw Issue.format }
            firstOrder = p.maxOrder
            let k = min(1,p.canvasWidth*0.9/max(1,art.width),p.canvasHeight*0.9/max(1,art.height))
            scale = registration?.scale ?? k
            origin = registration?.origin ?? Vec2(p.canvasWidth/2-art.center.x*k,p.canvasHeight/2-art.center.y*k)
            var clipGroup:UUID?, clipParent:UUID?
            for (i,item) in items.enumerated() {
                try Task.checkCancellation()
                var parent:UUID?
                for folder in item.groups { parent = try ensureFolder(folder,parent:parent) }
                if item.clipsToBase {
                    guard let id = clipGroup, clipParent == parent, item.adjustment == nil else {
                        throw PSDParser.PSDError.unsupported("剪贴层没有同组的像素底层")
                    }
                    parent = id
                } else {
                    clipGroup = nil
                    if i+1 < items.count && items[i+1].clipsToBase {
                        guard item.adjustment == nil, items[i+1].groups.last?.index == item.groups.last?.index else {
                            throw PSDParser.PSDError.unsupported("跨组或调整层剪贴")
                        }
                        clipParent = parent
                        let id = try clippingGroup(item,parent:parent)
                        clipGroup = id; parent = id
                    }
                }
                try add(item,parent:parent,isBase:!item.clipsToBase && clipGroup != nil)
            }
            // A repeated name without a stable Photoshop ID cannot safely
            // identify an update. Initial editable import is still valid.
            if !unique { for i in layers.indices { layers[i].psdBinding = nil } }
            var extents = [UUID:Rect]()
            for i in layers.indices.reversed() {
                let id = layers[i].id
                if let box = extents[id] { layers[i].bounds = box; layers[i].pivot = box.center }
                guard let parent = layers[i].parentID, !layers[i].tags.contains("psd-matte"),
                      !layers[i].bounds.isEmpty else { continue }
                let rect = layers[i].bounds
                extents[parent] = extents[parent]?.union(rect) ?? rect
            }
        }

        func mode(_ code:String) throws -> BlendMode? {
            guard let value = Self.modes[code] else { throw PSDParser.PSDError.unsupported("未支持的图层混合方式") }
            return value == .normal ? nil : value
        }

        /// Salt each role by its parent. Names are a fallback only, and
        /// never persisted in the link as a path or disclosed to a planner.
        struct Part {
            let key: MediaIdentity
            let record: Layer.PSDImportStamp.Record
            var sha256:String { key.sha256 }
        }
        func signature(parent:UUID?,role:String,id:UInt32?,name:String,detail:String,owner:Part? = nil) throws -> Part {
            let parentKey = parent.flatMap { index[$0] }.flatMap { layers[$0].psdBinding?.component }
            let source = id.map { "id:\($0)" } ?? "name:" + name
            let component = PortableMedia.fingerprint(try JSONEncoder().encode([parentKey?.sha256 ?? "root",role,source,detail]))
            let identity = owner?.record.source ?? PortableMedia.fingerprint(Data(source.utf8))
            let primary = role == "folder" || role == "clip" || role == "art"
            return Part(key:component,record:.init(source:identity,named:owner?.record.named ?? (id == nil),
                                                   primary:primary,parent:parentKey))
        }
        func maskInfo(_ mask:PSDParser.PixelMask?) -> String {
            guard let m = mask else { return "-" }
            return "\(m.left)/\(m.top)/\(m.width)/\(m.height)/\(m.outside)/\(m.density)/\(m.disabled)"
        }
        func geometry(_ x:Int,_ y:Int,_ w:Int,_ h:Int) -> Rect {
            Rect(minX:Double(x)*scale+origin.x,minY:Double(y)*scale+origin.y,
                 maxX:Double(x+w)*scale+origin.x,maxY:Double(y+h)*scale+origin.y)
        }
        mutating func append(_ value:Layer,key:Part,original:MediaIdentity? = nil) throws {
            guard layers.count < 32768 else { throw Issue.bounds }
            var layer = value
            if !signatures.insert(key.key).inserted { unique = false }
            layer.psdBinding = .init(batch:batch,component:key.key,original:original,
                                     registration:.init(origin:origin,scale:scale),sourceIndex:layers.count,record:key.record)
            if let parent = layer.parentID, let i = index[parent] { layers[i].childIDs.append(layer.id) }
            layer.order = firstOrder + layers.count + 1
            index[layer.id] = layers.count
            layers.append(layer)
        }

        @discardableResult mutating func image(_ pixels:[UInt8],_ x:Int,_ y:Int,_ w:Int,_ h:Int,
                                               layer:Layer,key:Part) throws -> UUID {
            // PSD planes are straight, not premultiplied. Avoid the old
            // UIKit round trip, which brightened translucent edges.
            let png = try SequencePNG.encodeStraight(pixels,width:w,height:h,color:.linearSRGB)
            bytes += png.count
            guard bytes <= 96*1024*1024 else { throw Issue.bounds }
            let asset = Asset(name:layer.name,pngBase64:png.base64EncodedString())
            assets.append(asset)
            var copy = layer
            copy.assetID = asset.id
            let b = geometry(x,y,w,h)
            copy.bounds = b; copy.pivot = b.center
            try append(copy,key:key,original:PortableMedia.fingerprint(png))
            return copy.id
        }

        mutating func matte(_ m:PSDParser.PixelMask?,parent:UUID?,owner:Part,
                            name:String) throws -> MaskStencil? {
            guard let m else { return nil }
            if m.disabled { disabled += 1; return nil }
            guard m.width*m.height == m.samples.count else { throw Issue.format }
            if m.samples.isEmpty && m.outside == 255 { return nil }
            let w = max(1,m.width), h = max(1,m.height)
            guard w*h <= 16_777_216 else { throw Issue.bounds }
            var pixels = [UInt8](repeating:255,count:w*h*4)
            for i in 0..<(w*h) {
                let v = m.samples.isEmpty ? m.outside : m.samples[i]
                pixels[4*i+3] = m.outside == 255 ? 255-v : v
            }
            let source = Layer(name:name+" · 像素蒙版",kind:.image,parentID:parent,order:0,visible:false,tags:["psd","psd-matte"])
            let key = try signature(parent:parent,role:"mask",id:nil,name:owner.sha256,detail:maskInfo(m),owner:owner)
            let id = try image(pixels,m.left,m.top,w,h,layer:source,key:key)
            masks += 1
            // Coverage = 1 - density * (1 - sample). A reveal-all mask
            // must stay white OUTSIDE its rectangle, including after edits.
            return MaskStencil(source:id,operation:.subtract,inverted:m.outside == 0,opacity:Double(m.density)/255)
        }

        /// The vector expression is evaluated FIRST, then multiplied by the
        /// independent pixel mask and clip-base coverage. Appending an additive
        /// path after the raster would restore pixels outside that raster.
        mutating func stencils(_ vector:PSDParser.VectorMask?,_ pixel:PSDParser.PixelMask?,
                               parent:UUID?,owner:Part,name:String,
                               coverage:UUID? = nil) throws -> [MaskStencil] {
            var stack = [MaskStencil]()
            if let m = vector, !m.disabled {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                // Match original PSD-space geometry, not the user's editable
                // transformed art. Local keys must survive a pixel refresh.
                let digest = PortableMedia.fingerprint(try encoder.encode(m)).sha256
                let label = String(name.unicodeScalars.filter {
                    CharacterSet.alphanumerics.contains($0) || "_.·#-".unicodeScalars.contains($0)
                }.prefix(54))
                for (i,contour) in m.contours.enumerated() {
                    let knots = contour.knots
                    guard let first = knots.first else { throw Issue.format }
                    func xy(_ x:Double,_ y:Double) -> Vec2 { Vec2(origin.x+scale*x,origin.y+scale*y) }
                    var commands:[PathCommand] = [.move(xy(first.x,first.y))]
                    for j in knots.indices {
                        let a = knots[j], b = knots[(j + 1) % knots.count]
                        commands.append(.cubic(c1:xy(a.outX,a.outY),c2:xy(b.inX,b.inY),to:xy(b.x,b.y)))
                    }
                    commands.append(.close)
                    let art = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:commands)])
                    guard !art.bounds.isEmpty else { throw PSDParser.PSDError.unsupported("退化矢量蒙版") }
                    let layer = Layer(name:label+"·矢量蒙版\(i+1)",kind:.vector,parentID:parent,visible:false,
                                      art:art,pivot:art.bounds.center,bounds:art.bounds,tags:["psd","psd-matte","psd-vector-mask"])
                    let key = try signature(parent:parent,role:"vectorMask",id:nil,name:owner.sha256,detail:"\(digest)/\(i)",owner:owner)
                    try append(layer,key:key)
                    // De Morgan on the whole expression: !(A - B) = !A + B,
                    // !(A + B) = !A & !B, !(A & B) = !A + !B.
                    let entry:MaskStencil
                    if i == 0 {
                        let negative = (contour.operation == 2) != m.inverted
                        if m.density < 255 {
                            entry = .init(source:layer.id,operation:.subtract,inverted:!negative,opacity:Double(m.density)/255)
                        } else { entry = .init(source:layer.id,inverted:negative) }
                    } else {
                        switch contour.operation {
                        case 1: entry = .init(source:layer.id,operation:m.inverted ? .intersect : .add,inverted:m.inverted)
                        case 2: entry = .init(source:layer.id,operation:m.inverted ? .add : .subtract)
                        case 3: entry = .init(source:layer.id,operation:m.inverted ? .add : .intersect,inverted:m.inverted)
                        default: throw Issue.format
                        }
                    }
                    stack.append(entry)
                }
                vectors += 1; contours += m.contours.count
            } else if vector?.disabled == true { disabled += 1 }
            if let coverage { stack.append(.init(source:coverage,operation:stack.isEmpty ? .add : .intersect)) }
            if let raster = try matte(pixel,parent:parent,owner:owner,name:name) { stack.append(raster) }
            guard stack.count <= MaskStencil.limit else { throw PSDParser.PSDError.unsupported("蒙版堆栈超过 \(MaskStencil.limit) 层") }
            return stack
        }

        // An empty opacity track delegates to a smart driver in Pose and
        // otherwise evaluates to 1. Keep the import default for inspectors,
        // and also author a real holdable key when the PSD is translucent.
        // Refresh replaces pixels only, never this track or local edits.
        func opacity(_ amount:UInt8,on layer:inout Layer) {
            let alpha = Double(amount)/255
            layer.anim.opacity.defaultValue = alpha
            if amount < 255 { layer.anim.opacity.setKey(time:0,value:alpha,easing:.linear) }
        }

        mutating func ensureFolder(_ f:PSDParser.Folder,parent:UUID?) throws -> UUID {
            if let id = folders[f.index] { return id }
            var folder = Layer(name:f.name,kind:.group,parentID:parent,order:0,visible:f.visible,tags:["psd","group"])
            let key = try signature(parent:parent,role:"folder",id:f.sourceID,name:f.name,detail:maskInfo(f.mask))
            let isolated = f.blend != "pass" || f.opacity < 255 || f.mask?.disabled == false || f.vectorMask?.disabled == false
            if isolated { folder.isolatedGroup = true }
            if isolated && f.blend == "pass" { isolatedPass += 1 }
            if f.blend != "pass" { folder.blendMode = try mode(f.blend) }
            opacity(f.opacity,on:&folder)
            let i = layers.count
            try append(folder,key:key)
            folders[f.index] = folder.id
            let stack = try stencils(f.vectorMask,f.mask,parent:folder.id,owner:key,name:f.name)
            if !stack.isEmpty { layers[i].installMaskStack(stack) }
            return folder.id
        }

        /// Photoshop clips a stack to the original transparency of its
        /// base. Masking each sibling in place would double-count the alpha
        /// where a semitransparent base and an opaque highlight overlap.
        mutating func clippingGroup(_ item:PSDParser.Layer,parent:UUID?) throws -> UUID {
            var folder = Layer(name:item.name+" · 剪贴",kind:.group,parentID:parent,order:0,visible:item.visible,
                               tags:["psd","psd-clip"])
            folder.isolatedGroup = true
            opacity(item.opacity,on:&folder)
            folder.blendMode = try mode(item.blend)
            let key = try signature(parent:parent,role:"clip",id:item.sourceID,name:item.name,detail:maskInfo(item.mask))
            let i = layers.count
            try append(folder,key:key)
            let source = Layer(name:item.name+" · 底层透明度",kind:.image,parentID:folder.id,order:0,
                               visible:false,tags:["psd","psd-matte","psd-coverage"])
            let alphaKey = try signature(parent:folder.id,role:"coverage",id:nil,name:key.sha256,detail:"",owner:key)
            var pixels = item.rgba
            for j in stride(from:0,to:pixels.count,by:4) { pixels[j] = 255; pixels[j+1] = 255; pixels[j+2] = 255 }
            let id = try image(pixels,item.left,item.top,item.width,item.height,layer:source,key:alphaKey)
            let stack = try stencils(item.vectorMask,item.mask,parent:folder.id,owner:key,name:item.name,coverage:id)
            layers[i].installMaskStack(stack)
            clipping += 1
            return folder.id
        }

        mutating func add(_ item:PSDParser.Layer,parent:UUID?,isBase:Bool) throws {
            let shape = "\(item.left)/\(item.top)/\(item.width)/\(item.height)/" + maskInfo(item.mask)
            let key = try signature(parent:parent,role:isBase ? "base" : "art",id:item.sourceID,name:item.name,detail:shape)
            if let effect = item.adjustment {
                let marker = Layer(name:"调整: \(item.name) (\(effect))",kind:.group,parentID:parent,order:0,
                                   visible:false,tags:["psd","adjustment",effect])
                try append(marker,key:key)
                skipped += 1
                return
            }
            var layer = Layer(name:item.name,kind:.image,parentID:parent,order:0,visible:isBase || item.visible,tags:["psd"])
            var pixels = item.rgba
            if isBase {
                for j in stride(from:3,to:pixels.count,by:4) { pixels[j] = 255 }
            } else {
                opacity(item.opacity,on:&layer)
                layer.blendMode = try mode(item.blend)
                let stack = try stencils(item.vectorMask,item.mask,parent:parent,owner:key,name:item.name)
                if !stack.isEmpty { layer.installMaskStack(stack) }
            }
            if item.isSmartObject { proxies += 1; layer.tags.append("raster-proxy") }
            if item.proxyEffects { effects += 1 }
            try image(pixels,item.left,item.top,item.width,item.height,layer:layer,key:key)
            images += 1
            if first == nil { first = layer.id }
        }

        var summary:String {
            var text = "新增 \(images) 个图像图层 · \(folders.count) 组 · \(masks) 个像素蒙版 · \(clipping) 组剪贴。"
            if vectors > 0 { text += "\(vectors) 个矢量蒙版转为 \(contours) 条可编辑贝塞尔路径，可用「矢量点」打关键帧。蒙版路径独立于图层变换。" }
            if disabled > 0 { text += "跳过 \(disabled) 个已停用蒙版。" }
            if skipped+proxies+effects > 0 { text += "\(skipped) 个调整占位，\(proxies) 个智能对象用栅格预览，\(effects) 个含额外效果的图层仅保留像素。" }
            if isolatedPass > 0 { text += "\(isolatedPass) 个带蒙版或透明度的穿透组按隔离组合成。" }
            if !unique { text += "存在同名同位置且无唯一 ID 的图层，本批不可刷新。" }
            return text
        }
    }

    /// Ordinary merge still requires the entire old layout. Only the separate
    /// archive request may detach *whole* absent source records. The previous
    /// order includes hidden local archives, not unrelated interleaved art.
    private static func mergePSDLayout(_ result:PSDAssembly,into p:inout Project,batch:UUID,
                                       selected:[Int],assets:[UUID:Asset],detached:Set<UUID>,
                                       rows:inout [String],archiveRows:inout [String])
        throws -> (inserted:Int,moved:Int,upgraded:Int,first:UUID?) {
        let layout = try PSDArchiveLayout(in:p,batch:batch,selected:selected,detached:detached)
        let current = layout.active.filter { !detached.contains($0.id) }
        let legacy = current.allSatisfy { $0.psdBinding?.sourceIndex == nil && $0.psdBinding?.registration == nil }
        let previous = Set(current.map(\.id))
        var matching = [MediaIdentity:Layer]()
        for (i,l) in layout.active.enumerated() {
            guard let stamp = l.psdBinding, legacy || stamp.sourceIndex == i,
                  matching.updateValue(l,forKey:stamp.component) == nil else { throw Issue.psdInterleave }
        }
        var upgraded = 0
        var mapping = [UUID:UUID](), ordered = [Layer](), first:UUID?
        for incoming in result.layers {
            guard let stamp = incoming.psdBinding else { throw Issue.psdMismatch }
            mapping[incoming.id] = matching[stamp.component]?.id ?? incoming.id
        }
        var retained = 0, moved = 0, inserted = 0
        for (i,incoming) in result.layers.enumerated() {
            try Task.checkCancellation()
            guard var stamp = incoming.psdBinding, let id = mapping[incoming.id] else { throw Issue.psdMismatch }
            let parent = incoming.parentID.flatMap { mapping[$0] }
            let children = incoming.childIDs.compactMap { mapping[$0] }
            guard children.count == incoming.childIDs.count, incoming.parentID == nil || parent != nil else {
                throw Issue.psdMismatch
            }
            var layer:Layer
            let label:String
            if var local = matching[stamp.component] {
                // Do not import a foreign mask into an existing owner, or
                // overwrite edited paths, keys, local names, properties or rigs.
                guard retained < current.count, local.parentID == parent,
                      local.psdBinding?.record == nil || local.psdBinding?.record == stamp.record,
                      incoming.maskStencils.allSatisfy({ m in mapping[m.source].map(previous.contains) == true }),
                      !legacy || local.kind != .image || local.bounds == incoming.bounds else { throw Issue.psdInterleave }
                let reordered = current[retained].id != id
                if reordered { moved += 1 }
                retained += 1
                local.childIDs = children
                if local.psdBinding?.record == nil { upgraded += 1 }
                local.psdBinding?.record = stamp.record
                local.psdBinding?.registration = stamp.registration
                local.psdBinding?.sourceIndex = i
                layer = local
                label = reordered ? "调序" : "保留"
            } else {
                guard !previous.contains(id) else { throw Issue.psdMismatch }
                layer = incoming
                layer.parentID = parent; layer.childIDs = children
                layer.remapStencils { mapping[$0] }
                guard layer.maskStencils.count == incoming.maskStencils.count else { throw Issue.psdMismatch }
                stamp = .init(batch:batch,component:stamp.component,original:stamp.original,
                              registration:stamp.registration,sourceIndex:i,record:stamp.record)
                layer.psdBinding = stamp
                if let asset = layer.assetID {
                    guard let fresh = assets[asset] else { throw Issue.psdMismatch }
                    p.assets.append(fresh)
                }
                if first == nil && !layer.tags.contains("psd-matte") { first = id }
                inserted += 1
                label = "新增"
            }
            if i < 256 {
                let title = String(layer.name.prefix(96)).components(separatedBy:.controlCharacters).joined()
                rows.append("\(i+1) · \(label) · \(title)")
            }
            ordered.append(layer)
        }
        guard retained == current.count && retained + inserted == result.layers.count else { throw Issue.psdMismatch }
        if ordered.count > rows.count { rows.append("另有 \(ordered.count-rows.count) 项，清单只显示前 256 项。") }
        try layout.install(ordered,in:&p,archiveRows:&archiveRows)
        return (inserted,moved,upgraded,first)
    }

    static func importPSD(_ data:Data, into p:inout Project,refresh:Int? = nil) throws -> (String,UUID?) {
        var rows = [String](), archiveRows = [String]()
        return try applyPSD(data,into:&p,refresh:refresh,merge:false,archive:false,rows:&rows,archiveRows:&archiveRows)
    }

    private static func applyPSD(_ data:Data,into p:inout Project,refresh:Int?,merge:Bool,archive:Bool,
                                 rows:inout [String],archiveRows:inout [String]) throws -> (String,UUID?) {
        guard !archive || (merge && refresh != nil) else { throw Issue.psdMismatch }
        let parsed = try PSDParser.parse(data,requiringCompleteRecords:archive)
        guard let slot = refresh else {
            let result = try PSDAssembly(parsed,in:p)
            guard p.layers.count+result.layers.count <= 32768 else { throw Issue.bounds }
            p.assets += result.assets
            p.layers += result.layers
            return (result.summary,result.first)
        }
        let batches = psdBatches(in:p)
        guard slot > 0, batches.indices.contains(slot-1) else { throw Issue.psdMismatch }
        let id = batches[slot-1]
        let selected = p.layers.indices.filter { p.layers[$0].psdBinding?.batch == id }
        guard let cursor = selected.first else { throw Issue.psdMismatch }
        let registration = p.layers[cursor].psdBinding?.registration
        guard selected.allSatisfy({ p.layers[$0].psdBinding?.registration == registration }),
              registration?.valid != false else { throw Issue.psdInterleave }
        if merge {
            let source = parsed.compactMap(\.sourceID)
            guard source.count == Set(source).count else { throw Issue.psdMismatch }
        }
        let result = try PSDAssembly(parsed,in:p,registration:registration)
        guard result.unique else { throw Issue.psdMismatch }
        if !merge {
            // Use the source's last approved order, never an arbitrary local
            // painter order, to detect structural changes on the pixel watcher.
            let indices = selected.compactMap { p.layers[$0].psdBinding?.sourceIndex }
            guard result.layers.count == selected.count else { throw Issue.psdStructure }
            if !indices.isEmpty {
                guard indices.sorted() == Array(0..<selected.count) else { throw Issue.psdInterleave }
                for (i,position) in selected.enumerated() {
                    guard result.layers[indices[i]].psdBinding?.component == p.layers[position].psdBinding?.component else {
                        throw Issue.psdStructure
                    }
                }
            }
        }
        let locked = Set(p.linkedSceneList.flatMap { Array($0.layers.values) + [$0.groupID] })
        let editable = Set(PortableMedia.entries(in:p).compactMap { entry -> UUID? in
            if case .image(let key) = entry.id { return key }; return nil
        })
        var incoming = [MediaIdentity:Layer](), assets = [UUID:Asset](), originals = [UUID:Asset]()
        for layer in result.layers {
            guard let key = layer.psdBinding?.component, incoming.updateValue(layer,forKey:key) == nil else { throw Issue.psdMismatch }
        }
        for a in result.assets { assets[a.id] = a }
        for a in p.assets { guard originals.updateValue(a,forKey:a.id) == nil else { throw Issue.psdMismatch } }
        let detached = archive ? try PSDArchiveLayout.removalIDs(old:selected.map { p.layers[$0] },incoming:result.layers) : []
        guard incoming.count + detached.count >= selected.count else { throw Issue.psdMismatch }
        var changed = 0, focus:UUID?, removed = Set<UUID>(), draft = p, budget = 96*1024*1024
        for index in selected {
            try Task.checkCancellation()
            let old = p.layers[index]
            guard !locked.contains(old.id), let stamp = old.psdBinding else { throw Issue.psdMismatch }
            let replacement = incoming.removeValue(forKey:stamp.component)
            if detached.contains(old.id) {
                guard replacement == nil, old.stageLane == nil, old.jointPatch == nil else { throw Issue.psdMismatch }
            } else {
                guard replacement?.kind == old.kind else { throw Issue.psdMismatch }
            }
            if old.kind == .group { continue }
            if old.kind == .vector, old.tags.contains("psd-vector-mask"),
               detached.contains(old.id) || replacement?.tags.contains("psd-vector-mask") == true {
                // Component match above includes the incoming path digest.
                // Keep edited handles and animation rather than replacing them.
                continue
            }
            guard old.kind == .image, editable.contains(old.id), old.externalMedia == nil,
                  let previous = old.assetID, let original = originals[previous],
                  original.pngBase64.utf8.count <= 128*1024*1024, let blob = Data(base64Encoded:original.pngBase64),
                  blob.count <= budget, PortableMedia.fingerprint(blob) == stamp.original else { throw Issue.psdConflict }
            budget -= blob.count
            if detached.contains(old.id) { continue }
            guard let fresh = replacement?.assetID, let next = assets[fresh], let digest = replacement?.psdBinding?.original
            else { throw Issue.psdMismatch }
            if digest == stamp.original { continue }
            draft.layers[index].assetID = fresh
            draft.layers[index].psdBinding?.original = digest
            draft.assets.append(next)
            removed.insert(previous)
            if focus == nil || !old.tags.contains("psd-matte") { focus = old.id }
            changed += 1
        }
        var structural = ""
        if merge {
            let edit = try mergePSDLayout(result,into:&draft,batch:id,selected:selected,assets:assets,
                                          detached:detached,rows:&rows,archiveRows:&archiveRows)
            guard changed + edit.inserted + edit.moved + edit.upgraded + detached.count > 0 else { throw Issue.psdSame }
            focus = edit.first ?? focus
            structural = "第 \(slot) 批 PSD：新增 \(edit.inserted) 项（含组和蒙版），调序 \(edit.moved) 项，换图 \(changed) 项。保留原有名称、骨骼、关键帧、蒙版编辑和定位；不删除旧层。"
            if edit.upgraded > 0 { structural += "补记 \(edit.upgraded) 项源记录，供下次归档核对。" }
            if archive {
                guard !archiveRows.isEmpty && archiveRows.count == detached.count else { throw Issue.psdMismatch }
                structural += "另归档 \(detached.count) 项：从刷新批次脱离并隐藏到本机组，可重新打开组眼睛。"
            }
            if result.skipped + result.proxies + result.effects > 0 {
                structural += "源文件含调整占位、栅格代理或额外效果，请检查预演。"
            }
        } else {
            guard incoming.isEmpty else { throw Issue.psdMismatch }
            guard changed > 0 else { throw Issue.psdSame }
        }
        let unusedIDs = unused(in:draft)
        draft.assets.removeAll { removed.contains($0.id) && unusedIDs.contains($0.id) }
        try ProjectFile.validate(draft)
        p = draft
        if merge { return (structural,focus) }
        return ("第 \(slot) 批 PSD 更新 \(changed) 个图像或蒙版，保留现有层级、名称、顺序、混合、骨骼和关键帧。",focus)
    }

    /// One bounded read from the user's local choice. The caller retains
    /// this exact proposed project for review; commit never rereads the URL.
    static func selectedSVG(_ request:Request, file:URL, project:Project, at time:Double) throws
        -> (project:Project,focus:UUID?,message:String) {
        guard request.mode == .svg || request.mode == .svgArt,
              file.isFileURL, (file.host ?? "").isEmpty, file.pathExtension.lowercased() == "svg"
        else { throw Issue.source }
        guard time.isFinite, time >= 0, time <= project.duration,
              project.maxOrder <= Int.max-1_000_000, project.layers.count < 32768 else { throw Issue.bounds }
        try request.preflight(in:project)
        try Task.checkCancellation()
        let source = try PortableMediaFiles.snapshot(file,remaining:1_048_576).bytes
        var p = project
        guard let doc = String(data:source,encoding:.utf8), doc.contains("<svg"),
              !["<!doctype","<!entity","<script","<foreignobject","javascript:","@import"].contains(where:doc.lowercased().contains)
        else { throw Issue.format }
        var options = SVGScene.Options()
        options.center = Vec2(p.canvasWidth/2,p.canvasHeight/2); options.start = time
        options.strictArtwork = request.mode == .svgArt
        options.rootName = options.strictArtwork ? "静态 SVG" : "动态 SVG"
        if options.strictArtwork { options.makeRig = false }
        let summary = SVGScene.load(doc,into:&p,options:options)
        guard summary.layers > 1 else { throw Issue.format }
        if !options.strictArtwork && summary.tracks == 0 && summary.switches == 0 { throw Issue.motion }
        guard p.layers.count <= 32768 else { throw Issue.bounds }
        try ProjectFile.validate(p)
        let message = options.strictArtwork
            ? "新增 \(summary.layers) 层，\(summary.gradients) 处渐变填色、\(summary.masks) 个裁剪蒙版，可编辑路径和控制柄。"
            : "新增 \(summary.layers) 层，转换 \(summary.tracks) 条动画轨、\(summary.switches) 个切换层，起点 \(time) 秒。"
        return (p,summary.rootID,message)
    }

    static func review(_ ticket:StudioHandoff, in project:Project, at time:Double, files:[URL],
                       assignments:[PortableMedia.Target:Int] = [:],allowPSDReconnect:Bool = false) async throws -> Review {
        guard case .media(let request) = ticket.kind, time.isFinite, time >= 0, time <= project.duration,
              project.maxOrder <= Int.max-100000, project.layers.count < 32768 else { throw Issue.bounds }
        try request.preflight(in:project)
        let counts:ClosedRange<Int> = request.portable ? 1...64 : request.needsPicker ? (request.mode == .sequence ? 1...240 : 1...1) : 0...0
        guard request.mode == .routeBind || assignments.isEmpty,
              counts.contains(files.count), files.allSatisfy({ $0.isFileURL && ($0.host ?? "").isEmpty }),
              Set(files.map(\.standardizedFileURL)).count == files.count else { throw Issue.source }
        func read(_ i:Int, _ ext:String, limit:Int = 96*1024*1024) throws -> PortableMediaFiles.Snapshot {
            guard files.indices.contains(i), files[i].pathExtension.lowercased() == ext else { throw Issue.source }
            return try PortableMediaFiles.snapshot(files[i],remaining:limit)
        }
        try Task.checkCancellation()
        var p = project
        var focus:UUID?, result:String, preview = time, movieStem:StudioMovie.Stem?
        var psdSource:PSDFollow?
        var affected = [String](), archived = [String]()
        switch request.mode {
        case .routeBind,.routeRefresh:
            let plan = try PortableMediaFiles.portable(files,in:project,register:request.mode == .routeBind,assignments:assignments)
            #if ANIMUSE_CONTROLLER_HOST
            let directory = MovieFixtureHost.audioDirectory
            // PortableMediaTests runs the production transaction on room-tone,
            // MP4 and PNG sources. This specific controller fixture reads PNG only.
            let decoder = PortableMediaFiles.Decoder(
                still:{ try PNG($0).bytes },video:{ _,_ in throw Issue.format },audio:{ _ in throw Issue.format })
            #else
            let directory = ProjectStore.audioDirectory
            let decoder = PortableMediaFiles.Decoder.apple
            #endif
            let stage = try await PortableMediaFiles.stage(plan,in:project,directory:directory,decoder:decoder)
            let changed = plan.choices.filter { $0.target.stamp != $0.source.stamp }.count
            let detail = plan.registration ? "登记相对位置摘要，不改画面和声音。" :
                "其中 \(changed) 项内容不同。更新混音来源后，请在混音台重新应用。"
            var labels = [PortableMedia.Target:String]()
            for job in plan.sources {
                for item in job.targets { labels[item.id] = job.relativeLabel }
            }
            let rows = plan.choices.map { pick in
                let label = labels[pick.target.id] ?? "本机原件"
                return label + " → #\(pick.target.slot) · \(pick.target.id.title) · \(pick.target.name) · " +
                (pick.target.stamp == pick.source.stamp ? "内容相同" : "替换为同名新版")
            }
            let summary = "\(plan.sources.count) 个原件对应 \(rows.count) 项媒体。" + detail
            return Review(ticket:ticket.id,original:project,playhead:time,focus:nil,previewTime:time,
                          proposed:stage.project,summary:summary,movieStem:nil,portableStage:stage,
                          portableSources:plan.sources,affectedMedia:rows)
        case .movie,.movieSound,.moviePitch,.videoCut,.videoSync,.videoPitch:
            guard let movie = request.movie else { throw Issue.format }
            let item = try await movie.stage(files:files,in:project)
            p = item.proposed; focus = item.focus; result = item.summary
            preview = item.start; movieStem = item.stem
        case .psd,.psdUpdate,.psdMerge,.psdArchive:
            let source = try read(0,"psd")
            let slot = request.mode == .psd ? nil : request.number
            do {
                (result,focus) = try applyPSD(source.bytes,into:&p,refresh:slot,merge:request.structuralPSD,
                                              archive:request.mode == .psdArchive,rows:&affected,archiveRows:&archived)
            }
            catch Issue.psdSame where allowPSDReconnect && request.mode == .psdUpdate {
                result = "像素和源路径与当前批次一致。若要重新连接，请开启前台监看后确认；不会改动画面。"
            }
            let batches = psdBatches(in:p)
            let batch = slot.flatMap { n in batches.indices.contains(n-1) ? batches[n-1] : nil }
                ?? focus.flatMap { p.layer($0)?.psdBinding?.batch }
            if let batch { psdSource = PSDFollow(url:files[0],source:source,batch:batch,in:p) }
        case .svg,.svgArt:
            guard let file = files.first else { throw Issue.source }
            (p,focus,result) = try selectedSVG(request,file:file,project:project,at:time)
        case .video, .sequence:
            let frames:[ImageSequence.Frame], truncated:Bool
            var identities = [MediaIdentity]()
            if request.mode == .video {
                guard let url = files.first, ["mp4","mov","m4v"].contains(url.pathExtension.lowercased()) else { throw Issue.source }
                #if canImport(AVFoundation) && canImport(UIKit) && !ANIMUSE_CONTROLLER_HOST
                let decoded = try await video(url,request:request,clock:p.frameClock,fps:p.fps)
                frames = decoded.frames; identities = [decoded.stamp]; truncated = decoded.truncated
                #else
                throw Issue.format
                #endif
            } else {
                let urls = files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                var items = [ImageSequence.Frame](), remaining = 96*1024*1024
                for (i,url) in urls.enumerated() {
                    try Task.checkCancellation()
                    guard url.pathExtension.lowercased() == "png" else { throw Issue.source }
                    if i > 0 && urls[i-1].lastPathComponent.localizedStandardCompare(url.lastPathComponent) == .orderedSame { throw Issue.source }
                    let input = try PortableMediaFiles.snapshot(url,remaining:remaining)
                    let image = try PNG(input.bytes)
                    remaining -= image.bytes.count
                    if let first = items.first, first.width != Double(image.width) || first.height != Double(image.height) { throw Issue.mixed }
                    items.append(.init(name:String(format:"画格_%03d",i+1),pngBase64:image.bytes.base64EncodedString(),
                                       width:Double(image.width),height:Double(image.height)))
                    identities.append(input.stamp)
                }
                frames = items; truncated = false
            }
            let fps = p.fps
            guard let sequence = ImageSequence.build(project:&p,frames:frames,fps:fps,hold:request.number,
                                                     name:request.mode == .sequence ? "图片序列" : "视频参考") else { throw Issue.bounds }
            if request.mode == .video {
                try PortableMedia.identifyVideo(sequence.id,in:&p,fps:fps,hold:request.number,stamp:identities.first)
            } else {
                for (id,identity) in zip(sequence.childIDs,identities) {
                    guard let i = p.layerIndex(id) else { throw Issue.format }
                    p.layers[i].externalMedia = identity
                }
            }
            focus = sequence.id; preview = 0
            result = "\(frames.count) 张 × \(request.number) 帧 · \(p.frameClock.label) fps · \(p.frameClock.seconds(frames.count*request.number)) 秒。" + (truncated ? "已截短至抽帧上限。" : "")
        case .prune:
            let unused = unused(in:p)
            p.assets.removeAll { unused.contains($0.id) }
            result = "移除 \(unused.count) 个闲置内嵌素材。"
        case .replace,.compress:
            let index = request.number-1, old = project.assets[index]
            let replacement:Data, stamp:MediaIdentity?
            if request.mode == .replace {
                let snapshot = try read(0,"png")
                replacement = try PNG(snapshot.bytes).bytes; stamp = snapshot.stamp
            } else {
                guard old.pngBase64.utf8.count <= 56*1024*1024, let before = Data(base64Encoded:old.pngBase64),
                      let after = try PNG(before,repack:true).repacked else { throw Issue.format }
                replacement = after; stamp = nil
            }
            let next = Asset(name:old.name,pngBase64:replacement.base64EncodedString())
            guard old.pngBase64 != next.pngBase64 else { throw Issue.benefit }
            PortableMedia.sourceEdited(old.id,in:&p,replacement:stamp)
            var count = 0
            for i in p.layers.indices where p.layers[i].assetID == old.id {
                p.layers[i].assetID = next.id; count += 1
                if focus == nil { focus = p.layers[i].id }
            }
            p.assets[index] = next
            result = "影响 \(count) 个图层 · 内嵌数据 \(old.pngBase64.utf8.count) → \(next.pngBase64.utf8.count) 字节。"
        }
        try Task.checkCancellation()
        guard p.layers.count <= 32768, project != p || (allowPSDReconnect && psdSource != nil) else { throw Issue.bounds }
        try ProjectFile.validate(p)
        return Review(ticket:ticket.id,original:project,playhead:time,focus:focus,previewTime:preview,proposed:p,summary:result,movieStem:movieStem,affectedMedia:affected,archivedMedia:archived,psdSource:psdSource)
    }
}

#if canImport(AVFoundation) && canImport(UIKit) && !ANIMUSE_CONTROLLER_HOST
extension StudioMedia {
    // This is the only platform media boundary. No model-supplied destination,
    // remote URL or provider-controlled filename is ever passed to AVFoundation.
    static func video(_ url:URL,request:Request,clock:FrameClock,fps:Int) async throws ->
        (frames:[ImageSequence.Frame],stamp:MediaIdentity,truncated:Bool) {
        let decoded = try await video(url,clock:clock,fps:fps,measureTrack:false,checkEncodedBytes:{ _ in }) { _ in request }
        return (decoded.frames,decoded.stamp,decoded.truncated)
    }

    /// Resolve the cadence and extract frames from the same restricted
    /// snapshot. The caller receives a duration, never the asset or its URL.
    static func video(_ url:URL,clock:FrameClock,fps:Int,measureTrack:Bool,
                      checkEncodedBytes:(Int) throws -> Void, sampling:(Double) throws -> Request) async throws ->
        (frames:[ImageSequence.Frame],stamp:MediaIdentity,truncated:Bool,duration:Double) {
        let snapshot = try PortableMediaFiles.snapshot(url)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:folder) }
        let file = folder.appendingPathComponent("source."+snapshot.suffix)
        try snapshot.bytes.write(to:file,options:.withoutOverwriting)
        let asset = AVURLAsset(url:file,options:[AVURLAssetPreferPreciseDurationAndTimingKey:measureTrack,
                                               AVURLAssetReferenceRestrictionsKey:NSNumber(value:AVAssetReferenceRestrictions.forbidAll.rawValue),
                                               AVURLAssetAllowsCellularAccessKey:false,
                                               AVURLAssetAllowsExpensiveNetworkAccessKey:false,
                                               AVURLAssetAllowsConstrainedNetworkAccessKey:false])
        var duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw Issue.format }
        if measureTrack {
            try Task.checkCancellation()
            let tracks = try await asset.loadTracks(withMediaType:.video)
            guard let first = tracks.first else { throw Issue.format }
            // A longer (discarded) audio tail must not extend a short video.
            // Do not guess which of several tracks the generator composites.
            if tracks.count == 1 {
                let range = try await first.load(.timeRange)
                guard range.end.isNumeric, range.end.seconds > 0 else { throw Issue.format }
                duration = min(duration,range.end.seconds)
            }
        }
        try Task.checkCancellation()
        let request = try sampling(duration)
        guard let sample = ReferenceVideoClock(duration:duration,fps:fps,hold:request.number,
                                                limit:request.limit,denominator:clock.denominator) else { throw Issue.format }
        let generator = AVAssetImageGenerator(asset:asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:900,height:900)
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        var result = [ImageSequence.Frame](), remaining = 96*1024*1024, encoded = 0
        for i in 0..<sample.count {
            try Task.checkCancellation()
            let t = CMTime(value:Int64(i*sample.hold*clock.denominator),timescale:CMTimeScale(clock.numerator))
            let cg = try await generator.image(at:t).image
            guard let png = Exporter.pngData(cg), png.count <= remaining else { throw Issue.bounds }
            remaining -= png.count
            encoded += ((png.count + 2) / 3) * 4
            try checkEncodedBytes(encoded)
            let width = Double(cg.width), height = Double(cg.height)
            if let first = result.first, first.width != width || first.height != height { throw Issue.mixed }
            result.append(.init(name:String(format:"视频_%03d",i+1),pngBase64:png.base64EncodedString(),width:width,height:height))
        }
        return (result,snapshot.stamp,sample.truncated,duration)
    }
}
#endif

extension AppModel {
    /// Share the window's existing stop/undo/background lifecycle. Slow
    /// reads and decoding stay off the main actor. The snapshot cannot land
    /// after an edit, a different import, a new review or cancellation.
    private var psdCanRefresh:Bool {
        !portableMediaBusy && !isPlaying && drag == nil && strokePoints.isEmpty &&
        pendingStudioHandoff == nil && !inputActive && !baking
    }
    private func startPSDFollow(_ source:StudioMedia.PSDFollow) {
        endMediaWatch()
        guard let first = source.targets.first else { return }
        let epoch = documentEpoch
        watchedMedium = first
        watchedMediaTargets = source.targets
        #if ANIMUSE_CONTROLLER_HOST
        let interval:UInt64 = 25_000_000
        #else
        let interval:UInt64 = 2_000_000_000
        #endif
        mediaWatchTask = Task { @MainActor [weak self] in
            var observed = source, ticks = 0
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds:interval)
                    guard let vm = self, vm.documentEpoch == epoch, vm.watchedMedium == first else { return }
                    guard vm.psdCanRefresh else { continue }
                    let baseline = vm.project, token = vm.revision, current = observed
                    ticks += 1
                    let sweep = ticks >= 30
                    if sweep { ticks = 0 }
                    let job = Task.detached(priority:.utility) { try current.poll(baseline,force:sweep) }
                    let (next,updated) = try await withTaskCancellationHandler(
                        operation:{ try await job.value },onCancel:{ job.cancel() })
                    try Task.checkCancellation()
                    guard vm.documentEpoch == epoch, vm.watchedMedium == first else { return }
                    guard vm.psdCanRefresh, vm.revision == token, vm.project == baseline else { continue }
                    observed = next
                    if let updated {
                        vm.mutate(label:"自动刷新 PSD 图稿",coalesce:0) { $0 = updated }
                        vm.showToast("PSD 已刷新，保留本机绑定和关键帧。撤销会停止监看。")
                    }
                } catch {
                    guard !Task.isCancelled, let vm = self, vm.documentEpoch == epoch, vm.watchedMedium == first else { return }
                    vm.endMediaWatch()
                    vm.showToast("PSD 监看已停止，保留最后可用版本。新增或调序请从「合并 PSD 图层」单独确认。",error:true)
                    return
                }
            }
        }
    }

    func importChosenPSD(from url:URL,epoch:UUID,revision nonce:Int) async throws {
        func ready() -> Bool {
            documentEpoch == epoch && revision == nonce && pendingStudioHandoff == nil && pendingStudioReview == nil &&
                !inputActive && !isRecording && !baking && !renderQueue.isRunning && exportTask == nil
        }
        guard ready() else { throw StudioMedia.Issue.blocked }
        let ticket = StudioHandoff(kind:.media(.init(.psd)),epoch:epoch,revision:nonce,inChat:false,wasPlaying:isPlaying)
        let base = project, at = currentTime
        let job = Task.detached(priority:.userInitiated) {
            try await StudioMedia.review(ticket,in:base,at:at,files:[url])
        }
        let item = try await withTaskCancellationHandler(operation:{ try await job.value },onCancel:{ job.cancel() })
        try Task.checkCancellation()
        guard ready(), base == project else { throw StudioMedia.Issue.stale }
        mutate(label:"导入分层 PSD",coalesce:0) { $0 = item.proposed }
        if let id = item.focus { selection = .layer(id); selectedPoint = nil; selectedKeys = [] }
        showToast(item.summary)
    }

    func mediaReady(_ ticket:StudioHandoff) -> Bool {
        guard case .media = ticket.kind else { return false }
        return ticket.matches(epoch:documentEpoch,revision:revision) && pendingStudioHandoff?.id == ticket.id &&
            !inputActive && !isRecording && !baking && !isPlaying && !renderQueue.isRunning && exportTask == nil
    }
    func stageMedia(_ ticket:StudioHandoff, files:[URL],
                    assignments:[PortableMedia.Target:Int] = [:],allowPSDReconnect:Bool = false) async throws -> StudioMedia.Review {
        guard mediaReady(ticket) else { throw StudioMedia.Issue.stale }
        let base = project, position = currentTime
        let job = Task.detached(priority:.userInitiated) {
            try await StudioMedia.review(ticket,in:base,at:position,files:files,assignments:assignments,allowPSDReconnect:allowPSDReconnect)
        }
        let draft = try await withTaskCancellationHandler(operation:{ try await job.value },onCancel:{ job.cancel() })
        try Task.checkCancellation()
        guard mediaReady(ticket), base == project, position == currentTime else { throw StudioMedia.Issue.stale }
        return draft
    }
    func acceptMedia(_ ticket:StudioHandoff, review:StudioMedia.Review, follow:Bool = false) throws {
        guard mediaReady(ticket), review.ticket == ticket.id, currentTime == review.playhead,
              project == review.original else { throw StudioMedia.Issue.stale }
        guard !review.reconnectsPSD || follow else { throw StudioMedia.Issue.psdSame }
        try ProjectFile.validate(review.proposed)
        try Task.checkCancellation()
        if let stem = review.movieStem {
            #if ANIMUSE_CONTROLLER_HOST
            let directory = MovieFixtureHost.audioDirectory
            #else
            let directory = ProjectStore.audioDirectory
            #endif
            try stem.install(for:review.proposed,in:directory)
        }
        let changed = project != review.proposed
        let soundChanged = project.audio != review.proposed.audio
        if review.portableStage != nil || review.followsPSD { endMediaWatch() }
        pendingStudioHandoff = nil
        if changed { mutate(label:"素材预演",coalesce:0) { $0 = review.proposed } }
        review.portableStage?.adopt()
        #if !ANIMUSE_CONTROLLER_HOST
        if soundChanged {
            audioRequestID = UUID()
            waveform = nil
            attachAudioPlayer()
        }
        // A model cannot encode or infer this opt-in; only the review toggle
        // passes true, and the watcher uses the exact reviewed URLs.
        if follow && !review.portableSources.isEmpty {
            startMediaWatch(sources:review.portableSources,directory:ProjectStore.audioDirectory,decoder:.apple)
        }
        #endif
        if follow, let source = review.psdSource { startPSDFollow(source) }
        if let focus = review.focus { selection = .layer(focus); selectedPoint = nil; selectedKeys = [] }
        scrub(to:review.previewTime)
        let message = (changed ? "已应用：" : "原内容一致：") + review.summary +
            (changed ? "可一次撤销。" : "") + (follow && review.canFollow ? "本窗口正在监看。" : "")
        if ticket.inChat { assistantNote(message) } else { showToast(message) }
    }
}
