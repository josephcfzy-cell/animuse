import Foundation
#if canImport(zlib)
import zlib
#elseif canImport(Compression)
import Compression
#endif

/// Moho 12+ uses a ZIP with one root Project.mohoproj JSON member (manual,
/// Appendix F). This is an edit-oriented subset, not a lossless document clone.
enum MohoExchange {
    typealias Object = [String: Any]
    static let mime = "application/x-vnd.lm_mohodoc"
    static let member = "Project.mohoproj"
    static let maxBytes = 32 * 1_048_576
    static let maxJSON = 16 * 1_048_576
    static let maxJSONDepth = 96, maxJSONNodes = 1_200_000

    struct Draft {
        var project: Project
        var version: Int
        var notes: [String]
        var receipt: MohoPreflight.Receipt?
        var structure: MohoSourceCounts?
        var shapeCount: Int { project.layers.reduce(0) { $0 + ($1.art?.shapes.count ?? 0) } }
        var pointKeys: Int { project.layers.reduce(0) { $0 + ($1.pointAnimation?.keys.count ?? 0) } }

        /// Preview on a transient copy. Creating or saving the document
        /// always uses the unmodified draft, never this audition placement.
        func audition(_ id: UUID?) -> Project {
            guard let id, let clip = project.actionList.first(where: { $0.id == id }) else { return project }
            var copy = project
            copy.actionInstances = [ActionInstance(clipID: id, name: "试演", start: 0, duration: clip.duration,
                                                   weight: 1, repeats: 1)]
            copy.duration = clip.duration + copy.frameClock.seconds(1)
            return copy
        }
    }

    struct Output {
        var bytes: Data
        /// Decoded from the actual exported bytes, not the original input.
        var preview: Draft
    }

    enum Problem: LocalizedError {
        case limit, format, container, inflate, malformed, empty, changed, compositeMatte, planeTravel
        var errorDescription: String? {
            switch self {
            case .limit: return "超出安全限制：文件 32 MiB、工程 JSON 16 MiB、画布 8192、时长 \(MohoPreflight.exchangeSeconds) 秒（按完整画格计），或几何/关键帧过多。"
            case .format: return "请选择 Moho 12 及之后的 .moho 或 Project.mohoproj。暂不读取 .anme。"
            case .container: return "工程压缩包损坏、加密或缺少唯一的 Project.mohoproj。"
            case .inflate: return "工程压缩数据无效或当前环境不支持 DEFLATE。"
            case .malformed: return "工程数据不完整，或图形、关键帧、层级结构不受支持。"
            case .empty: return "没有可转换的矢量形状或骨骼。未写入工程。"
            case .changed: return "当前工程已切换或修改，请重新预览。"
            case .planeTravel: return "Moho 交换暂不支持图层纵深移动；未生成文件，请保留 Animuse 工程或交付成片。"
            case .compositeMatte: return "此工程含组合成蒙版，Moho 交换无法无损写入。未生成文件；请保留 Animuse 工程或改用成片交付。"
            }
        }
    }

    /// Only a user-selected regular file is read. Archive members never
    /// become filesystem paths. No referenced assets, scripts or URLs are opened.
    static func load(_ url: URL) throws -> Draft {
        let bytes = try readSource(url)
        return try sourceDraft(bytes, name: url.deletingPathExtension().lastPathComponent)
    }

    /// Both explicit import surfaces capture the same metadata. Plain decode
    /// remains unattached for clean-export previews and generated documents.
    static func sourceDraft(_ bytes: Data, name: String) throws -> Draft {
        var draft = try decode(bytes, name: name)
        draft.project.mohoOrigin = PortableMedia.fingerprint(bytes)
        draft.project.mohoSourceCounts = draft.structure
        return draft
    }

    /// Count the raw document, not the reconstructed project. In particular a
    /// ParticleLayer can contain real MeshLayer children; the editor skips that
    /// subtree. Never follow external references or keep source names or IDs.
    static func structure(_ doc: Object) -> MohoSourceCounts {
        let styles = (doc["styles"] as? [Object])?.count
        var particles = 0, meshes = 0, skipped = 0, other = 0
        var remaining = 16_384, incomplete = false
        func visit(_ value: Any?, readable: Bool, depth: Int) {
            guard let value else { return }
            guard depth < 48, let children = value as? [Any] else { incomplete = true; return }
            for child in children {
                guard remaining > 0 else { incomplete = true; return }
                remaining -= 1
                guard let layer = child as? Object else { incomplete = true; continue }
                let type = layer["type"] as? String
                let descends: Bool
                switch type {
                case "BoneLayer", "GroupLayer", "SwitchLayer": descends = true
                case "MeshLayer":
                    meshes += 1
                    if !readable { skipped += 1 }
                    descends = false
                case "ParticleLayer": particles += 1; descends = false
                case nil: incomplete = true; descends = false
                default: other += 1; descends = false
                }
                visit(layer["layers"], readable: readable && descends, depth: depth + 1)
            }
        }
        visit(doc["layers"], readable: true, depth: 0)
        return MohoSourceCounts(styles: styles, particles: particles, meshes: meshes,
                                skippedMeshes: skipped, other: other, incomplete: incomplete)
    }

    static func readSource(_ url: URL) throws -> Data {
        guard url.isFileURL, ["moho", "mohoproj"].contains(url.pathExtension.lowercased()) else { throw Problem.format }
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // A URL caches the metadata it saw first. A source can be replaced on
        // disk under the same URL, so ask the file system for its size again.
        var url = url
        url.removeAllCachedResourceValues()
        #endif
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
              (1...maxBytes).contains(size) else { throw Problem.limit }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            guard bytes.count + chunk.count <= size else { throw Problem.limit }
            bytes.append(chunk)
        }
        guard bytes.count == size else { throw Problem.malformed }
        return bytes
    }

    static func decode(_ bytes: Data, name: String) throws -> Draft {
        let (_, doc, version) = try prepared(bytes)
        var draft = try MohoReader().read(doc, version: version, name: name)
        draft.structure = structure(doc)
        return draft
    }

    static func prepared(_ bytes: Data, overlay: Bool = false) throws -> (Data, Object, Int) {
        guard bytes.count <= maxBytes else { throw Problem.limit }
        let zipped = bytes.starts(with: [0x50, 0x4b])
        if overlay && zipped { _ = try OriginalPackage(bytes) }
        let json = zipped ? try extract(bytes) : Data(bytes)
        guard !json.isEmpty, json.count <= maxJSON else { throw Problem.limit }
        // Limit the object graph before Foundation allocates millions of tiny
        // arrays, and reject deep input before descending into nested layers.
        var depth = 0, nodes = 0, quoted = false, escaped = false
        for byte in json {
            if escaped { escaped = false; continue }
            if quoted && byte == 92 { escaped = true; continue }
            if byte == 34 { quoted.toggle(); continue }
            if quoted { continue }
            switch byte {
            case 91, 123: depth += 1; nodes += 1
            case 93, 125: depth -= 1
            case 44: nodes += 1
            case 0: throw Problem.format
            default: continue
            }
            guard (0...maxJSONDepth).contains(depth), nodes <= maxJSONNodes else { throw Problem.limit }
        }
        guard let doc = try? JSONSerialization.jsonObject(with: json) as? Object,
              doc["mime_type"] as? String == mime, doc["major_version"] as? Int == 1,
              let version = doc["version"] as? Int, version >= 1038 else { throw Problem.format }
        return (json, doc, version)
    }

    static func requireRepresentableMatte(_ project: Project) throws {
        guard !project.layers.contains(where:{ $0.planeTravel != nil }) else { throw Problem.planeTravel }
        guard CompositeMaskGraph.sources(in:project.layers).isEmpty else { throw Problem.compositeMatte }
    }

    static func encode(_ project: Project, includeProduction: Bool = false) throws -> Output {
        try requireRepresentableMatte(project)
        try MohoPreflight.checkFullTurns(project)
        try MohoPreflight.checkLiveBuckets(project)
        try ProjectFile.validate(project)
        let writer = MohoWriter(project)
        writer.includeProduction = includeProduction
        let doc = try writer.build()
        guard JSONSerialization.isValidJSONObject(doc) else { throw Problem.malformed }
        // Channel order is carried by arrays. Sorting every object's keys
        // performs locale-aware comparisons for tens of thousands of tiny
        // control dictionaries without affecting the interchange semantics.
        let json = try JSONSerialization.data(withJSONObject: doc, options: [.withoutEscapingSlashes])
        guard json.count <= maxJSON else { throw Problem.limit }
        let bytes = try archive(json)
        var preview = try decode(bytes, name: project.name)
        try verifyVisibility(project, readback: preview.project)
        preview.notes = Array(Set(preview.notes).union(writer.notes)).sorted()
        preview.receipt = MohoPreflight.inspect(project, includeProduction: includeProduction, output: preview.structure)
        return Output(bytes: bytes, preview: preview)
    }

    /// The plan checks Double arithmetic; the preview also sees the actual
    /// serialized numbers and channel associations. Imported bone IDs are
    /// fresh, so compare slots in the writer's single skeleton, not UUIDs.
    static func verifyVisibility(_ source: Project, readback: Project) throws {
        for layer in source.layers where MohoPreflight.supportsSmartVisibility(layer, in: source) {
            guard let original = layer.smartChannels?.first(where: { $0.property == .layerVisibility }),
                  let copy = readback.layer(layer.id)?.smartChannels?.first(where: { $0.property == .layerVisibility }),
                  let driver = source.boneIndex(original.driver), readback.boneIndex(copy.driver) == driver,
                  copy.stops.count == original.stops.count,
                  zip(original.stops, copy.stops).allSatisfy({
                      abs($0.angle - $1.angle) <= 1e-12 && $0.delta == $1.delta && $1.incoming?.hold == true
                  }) else { throw MohoPreflight.GateProblem.readback }
        }
    }

    static func archive(_ json: Data) throws -> Data {
        guard !json.isEmpty, json.count <= maxJSON else { throw Problem.limit }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".moho")
        defer { try? FileManager.default.removeItem(at: url) }
        let zip = try ZipWriter(url: url)
        try zip.add(name: member, data: json)
        try zip.finish()
        return try Data(contentsOf: url)
    }

    // Read only the bounded JSON entry. Do not inflate the thumbnail, assets
    // or unknown members, including entries containing traversal sequences.
    private static func extract(_ input: Data) throws -> Data {
        let b = input.startIndex == 0 ? input : Data(input)
        func u16(_ i: Int) -> Int { ZipReader.u16(b, i) }
        func u32(_ i: Int) -> Int { ZipReader.u32(b, i) }
        guard b.count >= 22 else { throw Problem.container }
        let last = b.count - 22
        guard let end = stride(from: last, through: max(0, last - 65535), by: -1).first(where: {
            u32($0) == 0x06054b50 && $0 + u16($0 + 20) == last
        }) else { throw Problem.container }
        let count = u16(end + 10), start = u32(end + 16)
        guard (1...256).contains(count), count == u16(end + 8), u32(end + 4) == 0,
              start + u32(end + 12) == end else { throw Problem.container }
        var pos = start, found: Data?
        let target = Data(member.utf8)
        for _ in 0..<count {
            guard pos + 46 <= end, u32(pos) == 0x02014b50 else { throw Problem.container }
            let n = u16(pos + 28), i = pos + 46
            let next = i + n + u16(pos + 30) + u16(pos + 32)
            guard next <= end else { throw Problem.container }
            defer { pos = next }
            guard b[i..<(i+n)] == target else { continue }
            let local = u32(pos + 42), method = u16(pos + 10), flags = u16(pos + 8)
            let packed = u32(pos + 20), size = u32(pos + 24), crc = u32(pos + 16)
            guard found == nil, u16(pos + 34) == 0, flags & ~0x080e == 0,
                  local + 30 + n <= start, u32(local) == 0x04034b50,
                  u16(local + 6) == flags, u16(local + 8) == method, u16(local + 26) == n,
                  b[(local+30)..<(local+30+n)] == target,
                  flags & 8 != 0 || (u32(local + 14) == crc && u32(local + 18) == packed &&
                                     u32(local + 22) == size) else { throw Problem.container }
            let dataStart = local + 30 + n + u16(local + 28)
            guard packed > 0, dataStart + packed <= start else { throw Problem.container }
            guard (1...maxJSON).contains(size) else { throw Problem.limit }
            let raw = b[dataStart..<(dataStart+packed)]
            let data: Data
            switch method {
            case 0: data = Data(raw)
            case 8: data = try unpack(raw, size)
            default: throw Problem.container
            }
            guard data.count == size, Int(ZipCRC32.checksum(data)) == crc else { throw Problem.container }
            found = data
        }
        guard pos == end, let found else { throw Problem.container }
        return found
    }

    /// Keep native resources opaque. Only the Project.mohoproj entry is
    /// rebuilt; resource bytes, compression, names and per-entry metadata are
    /// copied verbatim. No member is extracted to the filesystem.
    static func replacingProject(in original:Data, before:Data, after:Data) throws -> Data {
        guard original.starts(with:[0x50,0x4b]) else { return try archive(after) }
        let source = try OriginalPackage(original)
        guard before != after else { return original }
        let replacement = try OriginalPackage(archive(after))
        guard let project = replacement.entries.first else { throw Problem.container }
        var output = Data(), directory = Data(), count = 0
        func append(_ row:OriginalPackage.Entry, from package:OriginalPackage) {
            let offset = UInt32(output.count)
            output.append(package.bytes[row.local])
            var central = Data(package.bytes[row.central])
            var address = Data()
            address.appendLE(offset)
            central.replaceSubrange(42..<46,with:address)
            directory.append(central)
            count += 1
        }
        for entry in source.entries {
            // A thumbnail becomes stale after a project edit.
            if entry.name.lowercased() == "preview.jpg" { continue }
            if entry.name == member { append(project,from:replacement) }
            else { append(entry,from:source) }
        }
        let offset = UInt32(output.count)
        output.append(directory)
        output.appendLE(UInt32(0x06054b50))
        output.appendLE(UInt16(0)); output.appendLE(UInt16(0))
        output.appendLE(UInt16(count)); output.appendLE(UInt16(count))
        output.appendLE(UInt32(directory.count)); output.appendLE(offset)
        output.appendLE(UInt16(source.comment.count))
        output.append(source.comment)
        guard output.count <= maxBytes else { throw Problem.limit }
        let readback = try OriginalPackage(output)
        let originalResources = source.entries.filter { $0.name != member && $0.name.lowercased() != "preview.jpg" }
        let writtenResources = readback.entries.filter { $0.name != member }
        guard originalResources.map(\.name) == writtenResources.map(\.name),
              zip(originalResources,writtenResources).allSatisfy({
                  let sourceRecord = source.bytes[$0.0.central]
                  let outputRecord = readback.bytes[$0.1.central]
                  return source.bytes[$0.0.local] == readback.bytes[$0.1.local] &&
                      sourceRecord.prefix(42) == outputRecord.prefix(42) &&
                      sourceRecord.dropFirst(46) == outputRecord.dropFirst(46)
              }), try extract(output) == after else { throw MohoOverlay.Failure.verification }
        return output
    }

    private struct OriginalPackage {
        struct Entry {
            let name:String
            let local:Range<Int>
            let central:Range<Int>
        }
        let bytes:Data
        let entries:[Entry]
        let comment:Data

        init(_ input:Data) throws {
            let b = Data(input)
            func u16(_ i:Int) -> Int { ZipReader.u16(b,i) }
            func u32(_ i:Int) -> Int { ZipReader.u32(b,i) }
            let last = b.count-22
            guard last >= 0, b.count <= MohoExchange.maxBytes,
                  let end = stride(from:last,through:max(0,last-65535),by:-1).first(where:{
                      u32($0) == 0x06054b50 && $0+u16($0+20) == last
                  }) else { throw Problem.container }
            let start = u32(end+16), count = u16(end+10)
            guard (1...256).contains(count), count == u16(end+8), u32(end+4) == 0,
                  start+u32(end+12) == end else { throw Problem.container }
            var pos = start, rows:[Entry] = [], names = Set<String>()
            for _ in 0..<count {
                guard pos+46 <= end, u32(pos) == 0x02014b50, u16(pos+34) == 0 else { throw Problem.container }
                let n = u16(pos+28), next = pos+46+n+u16(pos+30)+u16(pos+32)
                guard n > 0, next <= end else { throw Problem.container }
                let nameBytes = b[(pos+46)..<(pos+46+n)]
                guard let name = String(data:nameBytes,encoding:.utf8), Self.safeName(name),
                      names.insert(Self.pathKey(name)).inserted
                else { throw MohoOverlay.Failure.members }
                let flags = u16(pos+8), method = u16(pos+10), offset = u32(pos+42)
                let crc = u32(pos+16), packed = u32(pos+20), size = u32(pos+24)
                let fileType = (u32(pos+38) >> 16) & 0xf000
                guard [0,0x4000,0x8000].contains(fileType), flags & ~0x080e == 0,
                      method == 0 || method == 8, size < Int(UInt32.max),
                      offset+30+n <= start, u32(offset) == 0x04034b50,
                      u16(offset+6) == flags, u16(offset+8) == method, u16(offset+26) == n,
                      b[(offset+30)..<(offset+30+n)] == nameBytes else { throw Problem.container }
                let lower = offset+30+n+u16(offset+28), upper = lower+packed
                guard upper <= start, method != 0 || packed == size else { throw Problem.container }
                if method == 0, Int(ZipCRC32.checksum(b[lower..<upper])) != crc { throw Problem.container }
                var stop = upper
                if flags & 8 != 0 {
                    // A signature is optional; a CRC can itself equal it.
                    func matches(_ i:Int) -> Bool {
                        i+12 <= start && u32(i) == crc && u32(i+4) == packed && u32(i+8) == size
                    }
                    if upper+16 <= start && u32(upper) == 0x08074b50 && matches(upper+4) { stop += 16 }
                    else if matches(upper) { stop += 12 }
                    else { throw Problem.container }
                } else {
                    guard u32(offset+14) == crc, u32(offset+18) == packed, u32(offset+22) == size else {
                        throw Problem.container
                    }
                }
                rows.append(.init(name:name,local:offset..<stop,central:pos..<next))
                pos = next
            }
            let ordered = rows.map(\.local).sorted { $0.lowerBound < $1.lowerBound }
            let files = Set(rows.filter { !$0.name.hasSuffix("/") }.map { Self.pathKey($0.name) })
            guard rows.allSatisfy({ entry in
                let path = Self.pathKey(entry.name)
                return path.indices.filter { path[$0] == "/" }.allSatisfy { !files.contains(String(path[..<$0])) }
            }) else { throw MohoOverlay.Failure.members }
            guard pos == end, rows.filter({ $0.name == MohoExchange.member }).count == 1,
                  zip(ordered,ordered.dropFirst()).allSatisfy({ $0.0.upperBound <= $0.1.lowerBound })
            else { throw Problem.container }
            bytes = b
            entries = rows
            comment = Data(b[(end+22)..<b.count])
        }

        private static func pathKey(_ name:String) -> String {
            let path = name.hasSuffix("/") ? String(name.dropLast()) : name
            return path.precomposedStringWithCanonicalMapping.lowercased()
        }

        private static func safeName(_ name:String) -> Bool {
            let path = name.hasSuffix("/") ? String(name.dropLast()) : name
            let components = path.split(separator:"/",omittingEmptySubsequences:false)
            return !path.isEmpty && !path.contains("\\") && !path.contains(":") &&
                path.rangeOfCharacter(from:.controlCharacters) == nil &&
                components.allSatisfy {
                    !$0.isEmpty && !$0.hasSuffix(".") && !$0.hasSuffix(" ") &&
                    !["lua","luac","lnk","command","sh","exe","bat"].contains((String($0) as NSString).pathExtension.lowercased())
                }
        }
    }

    private static func unpack(_ raw: Data, _ size: Int) throws -> Data {
        #if canImport(zlib)
        var stream = z_stream()
        guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw Problem.inflate
        }
        defer { inflateEnd(&stream) }
        var input = [UInt8](raw), output = [UInt8](repeating: 0, count: size + 1)
        let ok = input.withUnsafeMutableBufferPointer { src in
            output.withUnsafeMutableBufferPointer { dst in
                stream.next_in = src.baseAddress; stream.avail_in = uInt(src.count)
                stream.next_out = dst.baseAddress; stream.avail_out = uInt(dst.count)
                return inflate(&stream, Z_FINISH) == Z_STREAM_END && stream.avail_in == 0 && stream.avail_out == 1
            }
        }
        guard ok else { throw Problem.inflate }
        return Data(output.prefix(size))
        #elseif canImport(Compression)
        var result = [UInt8](repeating: 0, count: size + 1)
        let n = raw.withUnsafeBytes { src -> Int in
            guard let p = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(&result, size + 1, p, src.count, nil, COMPRESSION_ZLIB)
        }
        guard n == size else { throw Problem.inflate }
        return Data(result.prefix(n))
        #else
        throw Problem.inflate
        #endif
    }
}
