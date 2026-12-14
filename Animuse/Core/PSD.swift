import Foundation
#if canImport(Compression)
import Compression
#elseif canImport(zlib)
import zlib
#endif

/// Adobe PSD (v1): RGB/grayscale, 8/16 bit, raw, PackBits or ZIP, Unicode names,
/// layer rects, opacity and visibility. Enough to turn a layered PSD into Animuse image layers.
public enum PSDParser {
    /// Separate grayscale coverage plane, not an RGBA component. Its own
    /// rectangle may be smaller, larger, or offset from the artwork.
    public struct PixelMask: Hashable {
        public var left, top, width, height: Int
        public var outside, density: UInt8
        public var disabled: Bool
        public var samples: [UInt8] = []
    }

    /// Each closed component is a sequence of absolute document-space
    /// control points. No canvas transform, flattening or compositing here.
    public struct VectorMask: Hashable, Encodable {
        public struct Knot: Hashable, Encodable {
            public let inX, inY, x, y, outX, outY: Double
            public let linked: Bool
        }
        public struct Contour: Hashable, Encodable {
            public let operation: Int
            public let knots: [Knot]
        }
        public let contours: [Contour]
        public let inverted, disabled, unlinked: Bool
        public let density: UInt8
    }

    public struct Folder: Hashable {
        public let index: Int
        public let name: String
        public let visible: Bool
        public let opacity: UInt8
        public let blend: String
        public let mask: PixelMask?
        public let vectorMask: VectorMask?
        public let sourceID: UInt32?
    }
    public struct Layer: Hashable {
        public var name: String
        public var width: Int
        public var height: Int
        public var left: Int
        public var top: Int
        public var opacity: UInt8
        public var visible: Bool
        /// RGBA, row 0 = top.
        public var rgba: [UInt8]
        /// Group this layer sits in (from 'lsct' section dividers), nil at the root.
        public var groupName: String?
        /// Adjustment layer key ("curv", "levl", "hue2", …) – no pixels, imported as a placeholder.
        public var adjustment: String?
        /// Embedded smart object (SoLd / PlLd): pixels are the rasterised proxy.
        public var isSmartObject: Bool = false
        public var groups: [Folder] = []
        public var blend: String = "norm"
        public var mask: PixelMask?
        public var vectorMask: VectorMask?
        public var clipsToBase: Bool = false
        public var sourceID: UInt32?
        public var proxyEffects: Bool = false
    }

    public enum PSDError: Error, LocalizedError {
        case badSignature, truncated, unsupported(String), badCompression(Int)
        public var errorDescription: String? {
            switch self {
            case .badSignature: return "不是 PSD 文件"
            case .truncated: return "PSD 文件不完整"
            case .unsupported(let s): return "不支持的 PSD：\(s)"
            case .badCompression(let c): return "未知的 PSD 压缩方式 \(c)"
            }
        }
    }

    struct Reader {
        let data: Data
        var offset = 0
        init(_ d: Data) { data = d.startIndex == 0 ? d : Data(d) }
        mutating func bytes(_ n: Int) throws -> [UInt8] {
            guard n >= 0, offset + n <= data.count else { throw PSDError.truncated }
            defer { offset += n }
            return [UInt8](data[offset..<offset + n])
        }
        mutating func skip(_ n: Int) throws {
            guard n >= 0, n <= data.count - offset else { throw PSDError.truncated }
            offset += n
        }
        mutating func tag() throws -> String { String(decoding: try bytes(4), as: UTF8.self) }
        mutating func u8() throws -> UInt8 { try bytes(1)[0] }
        mutating func u16() throws -> UInt16 { let b = try bytes(2); return UInt16(b[0]) << 8 | UInt16(b[1]) }
        mutating func u32() throws -> UInt32 { let b = try bytes(4); return UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]) }
        mutating func i16() throws -> Int16 { Int16(bitPattern: try u16()) }
        mutating func i32() throws -> Int32 { Int32(bitPattern: try u32()) }
    }

    private struct Extra {
        var name = "layer", keys = Set<String>()
        var section: Int?
        var groupBlend: String?
        var sourceID: UInt32?
        var mask: PixelMask?
        var maskChannel = -2
        var vectorMask: VectorMask?
        var adjustment: String? {
            let effects: Set<String> = ["curv","levl","brit","blnc","hue2","satr","colr","expA","vibA","grdm","mixr","phsl","selc","nvsn","thrs","invr","post","clrL"]
            return keys.intersection(effects).sorted().first
        }
    }

    /// Adobe path resources: a 26-byte selector/record, vertical before
    /// horizontal, big-endian signed 8.24. Dimensions are the PSD document's
    /// (never the cropped plane or its owner's bounds).
    private static func vector(_ bytes: Data, width:Int, height:Int, density:UInt8) throws -> VectorMask {
        var r = Reader(bytes)
        guard try r.u32() == 3 else { throw PSDError.unsupported("矢量蒙版版本") }
        let flags = try r.u32()
        guard flags & ~7 == 0 else { throw PSDError.unsupported("矢量蒙版标记") }
        // psd-tools pads an odd number of records to a four-byte boundary.
        let pad = (bytes.count - 8) % 26
        guard pad == 0 || (pad == 2 && bytes.count % 4 == 0 && bytes.suffix(2).allSatisfy({ $0 == 0 })) else {
            throw PSDError.truncated
        }
        let end = bytes.count - pad
        guard end >= 34, try r.u16() == 6, try r.bytes(24).allSatisfy({ $0 == 0 }) else {
            throw PSDError.unsupported("矢量蒙版填充规则")
        }
        var contours = [VectorMask.Contour](), filled = false, total = 0
        func coordinate(_ source:inout Reader,_ dimension:Int) throws -> Double {
            let raw = Int(try source.i32())
            guard (-268435456..<268435456).contains(raw) else { throw PSDError.unsupported("矢量蒙版坐标越界") }
            return Double(raw) * Double(dimension) / 16777216
        }
        while r.offset < end {
            switch try r.u16() {
            case 8:
                guard !filled, try r.u16() <= 1 else { throw PSDError.unsupported("矢量蒙版初始填充") }
                filled = true
                try r.skip(22)
            case 7: try r.skip(24) // path clipboard rectangle does not affect coverage
            case 0:
                let n = Int(try r.u16()), op = Int(try r.i16())
                try r.skip(20)
                guard n >= 2, n <= 1364, total + n <= 4096, contours.count < 8 else {
                    throw PSDError.unsupported("矢量蒙版节点或路径数量")
                }
                guard n <= (end - r.offset)/26 else { throw PSDError.truncated }
                // XOR on an empty plane and a leading merge both seed it.
                // Never approximate subsequent XOR or winding-dependent merges.
                guard (1...3).contains(op) || (contours.isEmpty && (op == 0 || op == -1)) else {
                    throw PSDError.unsupported("矢量蒙版复合运算")
                }
                var knots = [VectorMask.Knot]()
                for _ in 0..<n {
                    let kind = try r.u16()
                    guard kind == 1 || kind == 2 else { throw PSDError.unsupported("矢量蒙版节点类型") }
                    let iy = try coordinate(&r,height), ix = try coordinate(&r,width)
                    let y = try coordinate(&r,height), x = try coordinate(&r,width)
                    let oy = try coordinate(&r,height), ox = try coordinate(&r,width)
                    knots.append(.init(inX:ix,inY:iy,x:x,y:y,outX:ox,outY:oy,linked:kind == 1))
                }
                total += n
                contours.append(.init(operation:max(1,op),knots:knots))
            default: throw PSDError.unsupported("仅支持闭合矢量蒙版")
            }
        }
        guard !contours.isEmpty, density == 255 || contours.count == 1 else {
            throw PSDError.unsupported("空蒙版或复合路径的非满密度蒙版")
        }
        return .init(contours:contours,inverted:flags & 1 != 0,disabled:flags & 4 != 0,
                     unlinked:flags & 2 != 0,density:density)
    }

    /// Additional information blocks occur once per layer. Bound every
    /// read to the declared block before interpreting names or parameters.
    private static func extra(_ bytes: Data, x:Int, y:Int, realMask:Bool, width:Int, height:Int) throws -> Extra {
        var r = Reader(bytes), info = Extra()
        var vectorDensity:UInt8 = 255, rendered = false, separate:PixelMask?
        let maskBytes = Int(try r.u32())
        if maskBytes > 0 {
            var m = Reader(Data(try r.bytes(maskBytes)))
            let t = Int(try m.i32()), l = Int(try m.i32()), b = Int(try m.i32()), right = Int(try m.i32())
            let outside = try m.u8(), flags = try m.u8(), relative = flags & 1 != 0
            guard (outside == 0 || outside == 255), (0...30000).contains(right-l), (0...30000).contains(b-t),
                  (right-l)*(b-t) <= 16_777_216 else { throw PSDError.unsupported("蒙版尺寸或默认值") }
            // -2 is the rendered combined channel; -3, when present, is
            // the uncombined mask, not another factor to multiply by.
            rendered = flags & 8 != 0
            if realMask {
                let rf = try m.u8(), bg = try m.u8()
                let rt = Int(try m.i32()), rl = Int(try m.i32()), rb = Int(try m.i32()), rr = Int(try m.i32())
                guard (bg == 0 || bg == 255), rf & 4 == 0, (0...30000).contains(rr-rl),
                      (0...30000).contains(rb-rt), (rr-rl)*(rb-rt) <= 16_777_216 else {
                    throw PSDError.unsupported("原始像素蒙版尺寸、反相或默认值")
                }
                separate = .init(left:rl + (rf & 1 != 0 ? x : 0),top:rt + (rf & 1 != 0 ? y : 0),
                                 width:rr-rl,height:rb-rt,outside:bg,density:255,disabled:rf & 2 != 0)
            }
            var density: UInt8 = 255
            if flags & 16 != 0 {
                let params = try m.u8()
                if params & 1 != 0 { density = try m.u8() }
                if params & 2 != 0 {
                    guard try m.bytes(8).allSatisfy({ $0 == 0 }) else { throw PSDError.unsupported("请先栅格化蒙版羽化") }
                }
                if params & 4 != 0 { vectorDensity = try m.u8() }
                if params & 8 != 0 {
                    guard try m.bytes(8).allSatisfy({ $0 == 0 }) else { throw PSDError.unsupported("请先栅格化矢量蒙版羽化") }
                }
                guard params & 0xf0 == 0 else { throw PSDError.unsupported("矢量蒙版参数") }
            }
            separate?.density = density
            guard flags & 4 == 0 else { throw PSDError.unsupported("旧式蒙版反相") }
            info.mask = PixelMask(left:l + (relative ? x : 0),top:t + (relative ? y : 0),
                                  width:right-l,height:b-t,outside:outside,density:density,disabled:flags & 2 != 0)
        }
        let rangeBytes = Int(try r.u32())
        try r.skip(rangeBytes)
        let length = Int(try r.u8())
        info.name = String(decoding:try r.bytes(length),as:UTF8.self)
        try r.skip((4-(length+1)%4)%4)
        while bytes.count - r.offset >= 12 {
            let tag = try r.tag()
            guard tag == "8BIM" || tag == "8B64" else { throw PSDError.truncated }
            let key = try r.tag(), n = Int(try r.u32()), end = r.offset + n
            guard end <= bytes.count else { throw PSDError.truncated }
            info.keys.insert(key)
            switch key {
            case "vmsk","vsms":
                guard info.vectorMask == nil, n <= 26 * 4120 + 10 else {
                    throw PSDError.unsupported("重复或过大的矢量蒙版")
                }
                info.vectorMask = try vector(Data(try r.bytes(n)),width:width,height:height,density:vectorDensity)
            case "lyid":
                guard n == 4 else { throw PSDError.truncated }
                info.sourceID = try r.u32()
            case "luni":
                guard n >= 4 else { throw PSDError.truncated }
                let units = Int(try r.u32())
                guard units <= (n-4)/2, units <= 65535 else { throw PSDError.truncated }
                let name = String(data:Data(try r.bytes(units*2)),encoding:.utf16BigEndian)?
                    .trimmingCharacters(in:CharacterSet(charactersIn:"\0"))
                if let name, !name.isEmpty { info.name = name }
            case "lsct","lsdk":
                guard n >= 4 else { throw PSDError.truncated }
                var type = Int(try r.u32())
                if n >= 8 {
                    let marker = try r.u32()
                    // Legacy Animuse blocks prefixed the type with version 1.
                    if type == 1 && (1...3).contains(marker) { type = Int(marker) }
                    else if marker == 0x3842494d && n >= 12 { info.groupBlend = try r.tag() }
                }
                if (1...3).contains(type) { info.section = type }
            default: break
            }
            r.offset = end
            if n%2 == 1 && r.offset < bytes.count { try r.skip(1) }
        }
        if info.vectorMask != nil {
            // A -2 raster proxy must not soften the same edge twice. Use
            // the real -3 user plane if present; an independent -2 is kept.
            if let separate { info.mask = separate; info.maskChannel = -3 }
            else if rendered { info.mask = nil; info.maskChannel = 0 }
        } else if vectorDensity != 255 { throw PSDError.unsupported("缺少矢量蒙版路径") }
        if info.name.isEmpty { info.name = "未命名图层" }
        return info
    }

    /// A real 16-bit Photoshop file may leave the normal table empty and
    /// store its layers in an Lr16 block after the global mask. Do not turn
    /// such a document into a single flattened frame.
    private static func layerTable(_ r:inout Reader,end:Int,bps:Int) throws -> Int {
        guard end > r.offset else { return 0 }
        let primary = Int(try r.u32()), start = r.offset
        guard primary <= end - start else { throw PSDError.truncated }
        if bps == 1 && primary > 0 { return primary }
        r.offset += primary
        if end-r.offset >= 4 {
            let global = Int(try r.u32())
            guard global <= end-r.offset else { throw PSDError.truncated }
            r.offset += global
        }
        while end-r.offset >= 12 {
            let sig = try r.tag()
            guard sig == "8BIM" || sig == "8B64" else { throw PSDError.truncated }
            let tag = try r.tag(), length = Int(try r.u32())
            guard length <= end-r.offset else { throw PSDError.truncated }
            if (tag == "Lr16" && bps == 2) || (tag == "Layr" && bps == 1) { return length }
            r.offset += length
            let pad = (4-length%4)%4
            if end-r.offset >= pad { r.offset += pad }
        }
        r.offset = start
        return primary
    }

    public static func parse(_ data: Data) throws -> [Layer] {
        try parse(data, requiringCompleteRecords:false)
    }

    /// A blank artwork or empty group is still a source record. It cannot
    /// safely be treated as a removed layer by the opt-in archive operation.
    static func parse(_ data:Data, requiringCompleteRecords complete:Bool) throws -> [Layer] {
        var r = Reader(data)
        guard try r.tag() == "8BPS" else { throw PSDError.badSignature }
        guard try r.u16() == 1 else { throw PSDError.unsupported("PSB 大型文档") }
        try r.skip(6)
        let headerChannels = Int(try r.u16()), docHeight = Int(try r.u32()), docWidth = Int(try r.u32())
        let depth = try r.u16(), mode = try r.u16()
        guard depth == 8 || depth == 16, mode == 1 || mode == 3 else {
            throw PSDError.unsupported("深度 \(depth)，颜色模式 \(mode)（支持 8/16 位 RGB 与灰度）")
        }
        guard (Int(mode)...56).contains(headerChannels), (1...30000).contains(docWidth),
              (1...30000).contains(docHeight) else { throw PSDError.unsupported("通道数或文档尺寸") }
        let bps = depth == 16 ? 2 : 1
        for _ in 0..<2 { let size = Int(try r.u32()); try r.skip(size) }
        let length = Int(try r.u32()), sectionEnd = r.offset + length
        guard sectionEnd <= data.count else { throw PSDError.truncated }
        let layerInfoLen = try layerTable(&r,end:sectionEnd,bps:bps)
        guard layerInfoLen > 0 else {
            guard !complete else { throw PSDError.unsupported("没有独立的源图层记录，不能归档") }
            r.offset = sectionEnd
            let comp = try readComposite(reader:&r,width:docWidth,height:docHeight,channels:headerChannels,bps:bps)
            return [Layer(name:"Background",width:docWidth,height:docHeight,left:0,top:0,opacity:255,visible:true,rgba:comp)]
        }
        let layerEnd = r.offset + layerInfoLen
        let count = abs(Int(try r.i16()))
        guard count <= 4096 else { throw PSDError.unsupported("图层超过 4096 个") }
        struct Meta {
            var top, left, width, height:Int
            var channels:[(id:Int,len:Int)]
            var opacity:UInt8
            var hidden, clipped:Bool
            var blend:String
            var info:Extra
            var rgba:[UInt8] = []
            var groups:[Folder] = []
        }
        var metas = [Meta](), remainingPixels = 48 * 1024 * 1024, remainingKnots = 32768
        for _ in 0..<count {
            try Task.checkCancellation()
            let top = Int(try r.i32()), left = Int(try r.i32()), h = Int(try r.i32())-top, w = Int(try r.i32())-left
            let n = Int(try r.u16())
            guard n <= 56, (0...30000).contains(w), (0...30000).contains(h),
                  w*h <= min(16_777_216,remainingPixels) else { throw PSDError.unsupported("图层像素预算") }
            remainingPixels -= w*h
            var channels = [(id:Int,len:Int)](), ids = Set<Int>()
            for _ in 0..<n {
                let id = Int(try r.i16()), len = Int(try r.u32())
                guard ids.insert(id).inserted else { throw PSDError.unsupported("图层通道重复") }
                channels.append((id,len))
            }
            guard try r.tag() == "8BIM" else { throw PSDError.badSignature }
            let blend = try r.tag(), opacity = try r.u8(), clipped = try r.u8(), flags = try r.u8()
            try r.skip(1)
            let extraLen = Int(try r.u32())
            guard clipped <= 1, extraLen <= layerEnd-r.offset else { throw PSDError.truncated }
            var info = try extra(Data(try r.bytes(extraLen)),x:left,y:top,realMask:ids.contains(-3),width:docWidth,height:docHeight)
            if let vector = info.vectorMask {
                // A zero-area parameter block without a raster channel is
                // metadata, not a black user mask over the whole document.
                if !ids.contains(-2), !ids.contains(-3), let m = info.mask, m.width*m.height == 0 {
                    info.mask = nil
                }
                remainingKnots -= vector.contours.reduce(0) { $0 + $1.knots.count }
                guard remainingKnots >= 0 else { throw PSDError.unsupported("文档矢量蒙版节点预算") }
            }
            if let mask = info.mask {
                remainingPixels -= mask.width*mask.height
                guard remainingPixels >= 0 else { throw PSDError.unsupported("蒙版像素预算") }
                if !mask.disabled && !ids.contains(info.maskChannel) && mask.width*mask.height != 0 {
                    throw PSDError.unsupported("缺少像素蒙版通道，请在源工程中栅格化蒙版")
                }
            } else if (ids.contains(-2) && info.maskChannel != 0) || ids.contains(-3) { throw PSDError.truncated }
            if info.section != nil && clipped == 1 { throw PSDError.unsupported("作为剪贴层的文件夹") }
            metas.append(Meta(top:top,left:left,width:w,height:h,channels:channels,opacity:opacity,
                              hidden:flags & 2 != 0,clipped:clipped == 1,blend:info.groupBlend ?? blend,info:info))
        }
        for i in metas.indices {
            try Task.checkCancellation()
            let m = metas[i]
            var plane = [Int:[UInt8]]()
            for ch in m.channels {
                guard ch.len >= 2, ch.len <= layerEnd-r.offset else { throw PSDError.truncated }
                let end = r.offset + ch.len
                let maskPlane = ch.id < -1 && ch.id == m.info.maskChannel
                let w = maskPlane ? m.info.mask?.width ?? 0 : m.width
                let h = maskPlane ? m.info.mask?.height ?? 0 : m.height
                guard maskPlane || (-1...2).contains(ch.id), w > 0, h > 0 else { r.offset = end; continue }
                let bytes = try decodePlane(reader:&r,w:w,h:h,bps:bps,end:end)
                if maskPlane { metas[i].info.mask?.samples = bytes }
                else { plane[ch.id] = bytes }
            }
            if m.info.section == nil && m.info.adjustment == nil && m.width*m.height > 0 {
                guard plane[0] != nil,mode == 1 || (plane[1] != nil && plane[2] != nil) else {
                    throw PSDError.unsupported("缺少栅格颜色通道")
                }
                metas[i].rgba = compose(width:m.width,height:m.height,r:plane[0],g:plane[mode == 1 ? 0 : 1],
                                        b:plane[mode == 1 ? 0 : 2],a:plane[-1])
            }
        }
        guard r.offset <= layerEnd else { throw PSDError.truncated }
        // Reconstruct ancestry only after the pixel data. A group's mask can
        // appear after its children. Record indices, never names, define scope.
        var stack = [Folder]()
        let reverse = metas.compactMap(\.info.section).first == 3
        for offset in metas.indices {
            let i = reverse ? metas.count-1-offset : offset, m = metas[i]
            switch m.info.section {
            case 1, 2:
                guard stack.count < 64 else { throw PSDError.unsupported("图层组过深") }
                stack.append(Folder(index:i,name:m.info.name,visible:!m.hidden,opacity:m.opacity,
                                    blend:m.blend,mask:m.info.mask,vectorMask:m.info.vectorMask,sourceID:m.info.sourceID))
            case 3:
                guard stack.popLast() != nil else { throw PSDError.truncated }
            default: metas[i].groups = stack
            }
        }
        guard stack.isEmpty else { throw PSDError.truncated }
        var layers = [Layer]()
        for m in metas where m.info.section == nil {
            let flags = m.info.keys
            guard m.info.adjustment != nil || !m.rgba.isEmpty else {
                if complete { throw PSDError.unsupported("存在空图层，不能判断为移除") }
                if m.clipped { throw PSDError.unsupported("空剪贴层") }
                continue
            }
            layers.append(Layer(name:m.info.name,width:m.info.adjustment == nil ? m.width : 0,
                                height:m.info.adjustment == nil ? m.height : 0,left:m.left,top:m.top,
                                opacity:m.opacity,visible:!m.hidden,rgba:m.rgba,groupName:m.groups.last?.name,
                                adjustment:m.info.adjustment,isSmartObject:!flags.isDisjoint(with:["SoLd","PlLd","SoLE","plLd"]),
                                groups:m.groups,blend:m.blend,mask:m.info.mask,vectorMask:m.info.vectorMask,clipsToBase:m.clipped,sourceID:m.info.sourceID,
                                proxyEffects:!flags.isDisjoint(with:["lfx2","lrFX","TySh","iOpa"])))
        }
        if complete {
            let used = Set(layers.flatMap { $0.groups.map(\.index) })
            for i in metas.indices where metas[i].info.section == 1 || metas[i].info.section == 2 {
                guard used.contains(i) else { throw PSDError.unsupported("存在空组，不能判断为移除") }
            }
        }
        return layers
    }

    private static func decodePlane(reader r:inout Reader,w:Int,h:Int,bps:Int,end:Int) throws -> [UInt8] {
        let compression = Int(try r.u16()), n = w*h*bps
        var bytes:[UInt8]
        switch compression {
        case 0:
            guard n <= end-r.offset else { throw PSDError.truncated }
            bytes = try r.bytes(n)
        case 1:
            guard 2*h <= end-r.offset else { throw PSDError.truncated }
            var rows = [Int]()
            for _ in 0..<h { rows.append(Int(try r.u16())) }
            guard rows.reduce(0,+) <= end-r.offset else { throw PSDError.truncated }
            bytes = try decodeRLE(rows:rows,width:w*bps,reader:&r)
        case 2, 3:
            bytes = try unzip(r.bytes(end-r.offset),expected:n)
            if compression == 3 {
                // Predict over full 16-bit samples, restarting on every row.
                for y in 0..<h {
                    let start = y*w*bps
                    if bps == 1 {
                        for i in start+1..<start+w { bytes[i] &+= bytes[i-1] }
                    } else {
                        var last:UInt16 = 0
                        for i in stride(from:start,to:start+2*w,by:2) {
                            last &+= UInt16(bytes[i]) << 8 | UInt16(bytes[i+1])
                            bytes[i] = UInt8(last >> 8); bytes[i+1] = UInt8(truncatingIfNeeded:last)
                        }
                    }
                }
            }
        default: throw PSDError.badCompression(compression)
        }
        guard r.offset == end || (r.offset+1 == end && r.data[r.offset] == 0) else { throw PSDError.truncated }
        r.offset = end
        return to8(bytes,bps)
    }

    /// Decode exactly one RFC 1950 stream, with a one-byte overrun guard.
    /// Apple's Compression framework expects the raw DEFLATE payload.
    private static func unzip(_ zipped:[UInt8],expected n:Int) throws -> [UInt8] {
        guard zipped.count > 6, (1...33_554_432).contains(n) else { throw PSDError.truncated }
        var bytes = [UInt8](repeating:0,count:n+1)
        #if canImport(Compression)
        guard zipped[0] & 15 == 8, zipped[0] >> 4 <= 7, zipped[1] & 32 == 0,
              (Int(zipped[0])*256 + Int(zipped[1])) % 31 == 0 else { throw PSDError.truncated }
        let count = zipped.withUnsafeBufferPointer { source in
            compression_decode_buffer(&bytes,n+1,source.baseAddress!.advanced(by:2),source.count-6,nil,COMPRESSION_ZLIB)
        }
        guard count == n else { throw PSDError.truncated }
        bytes.removeLast()
        var a = 1, b = 0
        for value in bytes { a = (a+Int(value))%65521; b = (b+a)%65521 }
        let checksum = [UInt8(b>>8),UInt8(b&255),UInt8(a>>8),UInt8(a&255)]
        guard zipped.suffix(4).elementsEqual(checksum) ||
              (zipped.last == 0 && zipped.dropLast().suffix(4).elementsEqual(checksum)) else { throw PSDError.truncated }
        return bytes
        #elseif canImport(zlib)
        var written = uLong(n+1), used = uLong(zipped.count)
        guard uncompress2(&bytes,&written,zipped,&used) == Z_OK, written == n,
              used == zipped.count || (used+1 == zipped.count && zipped.last == 0) else { throw PSDError.truncated }
        bytes.removeLast()
        return bytes
        #else
        throw PSDError.badCompression(2)
        #endif
    }

    /// 16-bit samples → 8-bit by keeping the high byte.
    static func to8(_ bytes: [UInt8], _ bps: Int) -> [UInt8] {
        guard bps == 2 else { return bytes }
        var out = [UInt8](repeating: 0, count: bytes.count / 2)
        for i in 0..<out.count { out[i] = bytes[i * 2] }
        return out
    }

    /// Reads the flattened composite image (raw or RLE, 8/16-bit, RGB or gray).
    static func readComposite(reader: inout Reader, width: Int, height: Int, channels: Int, bps: Int) throws -> [UInt8] {
        guard width > 0, height > 0, channels > 0 else { return [] }
        let compression = Int(try reader.u16())
        var planes: [Int: [UInt8]] = [:]
        let n = width * height
        guard n <= 16_777_216, n * channels * bps <= 128*1024*1024 else { throw PSDError.unsupported("合并图尺寸") }
        // The flattened image has one length table for *all* planes.
        var counts = [Int]()
        if compression == 1 {
            for _ in 0..<(height*channels) { counts.append(Int(try reader.u16())) }
        }
        for c in 0..<channels {
            var bytes: [UInt8]
            switch compression {
            case 0: bytes = try reader.bytes(n * bps)
            case 1:
                let rows = Array(counts[c*height..<(c+1)*height])
                bytes = try decodeRLE(rows: rows, width: width * bps, reader: &reader)
            default: throw PSDError.badCompression(compression)
            }
            planes[c] = to8(bytes, bps)
        }
        let hasAlpha = channels >= 2 && (channels == 2 || channels == 4)
        let gray = channels <= 2
        return compose(width: width, height: height, r: planes[0], g: gray ? planes[0] : planes[1], b: gray ? planes[0] : planes[2], a: hasAlpha ? planes[channels - 1] : nil)
    }

    static func decodeRLE(rows: [Int], width: Int, reader: inout Reader) throws -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(rows.count * max(1, width))
        for rowCount in rows {
            let src = try reader.bytes(rowCount)
            var i = 0
            var written = 0
            while i < src.count, written < width {
                let n = Int8(bitPattern: src[i]); i += 1
                if n >= 0 {
                    let count = Int(n) + 1
                    guard i + count <= src.count, count <= width-written else { throw PSDError.truncated }
                    out.append(contentsOf: src[i..<i + count]); i += count; written += count
                } else if n != -128 {
                    let count = 1 - Int(n)
                    guard i < src.count, count <= width-written else { throw PSDError.truncated }
                    out.append(contentsOf: [UInt8](repeating: src[i], count: count)); i += 1; written += count
                }
            }
            guard written == width, src[i...].allSatisfy({ $0 == 128 }) else { throw PSDError.truncated }
        }
        return out
    }

    static func compose(width: Int, height: Int, r: [UInt8]?, g: [UInt8]?, b: [UInt8]?, a: [UInt8]?) -> [UInt8] {
        let n = max(0, width) * max(0, height)
        var out = [UInt8](repeating: 0, count: n * 4)
        for i in 0..<n {
            out[i * 4] = r?[i] ?? 0
            out[i * 4 + 1] = g?[i] ?? 0
            out[i * 4 + 2] = b?[i] ?? 0
            out[i * 4 + 3] = (a?[i] ?? 255)
        }
        return out
    }
}
