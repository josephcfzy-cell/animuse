import Foundation

/// Minimal ZIP writer (method "stored", UTF-8 names). PNG/JPEG data is already compressed, so
/// a stored archive is just as small as a deflated one and needs no compression library.
public final class ZipWriter {
    private struct Entry { var name: Data; var crc: UInt32; var size: UInt32; var offset: UInt32 }
    private let handle: FileHandle
    private var entries: [Entry] = []
    private var offset: UInt32 = 0
    private var directoryBytes: UInt64 = 0
    private var finished = false
    public private(set) var fileCount = 0

    public init(url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let h = try? FileHandle(forWritingTo: url) else { throw ZipError.cannotOpen }
        handle = h
    }

    public enum ZipError: LocalizedError {
        case cannotOpen, writeFailed, alreadyFinished, exceedsZIP32
        public var errorDescription: String? {
            switch self {
            case .cannotOpen: return "无法创建 ZIP 文件。"
            case .writeFailed: return "ZIP 写入失败，请检查剩余空间。"
            case .alreadyFinished: return "ZIP 文件已关闭。"
            case .exceedsZIP32: return "文件大小、名称或条目数量超出 ZIP 格式限制。"
            }
        }
    }

    public func add(name: String, data: Data, date: Date = Date()) throws {
        guard !finished else { throw ZipError.alreadyFinished }
        let nameData = Data(name.utf8)
        // ZIP32 only. Account for the directory and footer *before* writing
        // this frame so large PNG sequences report an error instead of trapping.
        let nextDirectoryBytes = directoryBytes + 46 + UInt64(nameData.count)
        let nextOffset = UInt64(offset) + 30 + UInt64(nameData.count) + UInt64(data.count)
        guard nameData.count <= Int(UInt16.max), fileCount < Int(UInt16.max),
              nextOffset + nextDirectoryBytes + 22 <= UInt64(UInt32.max) else { throw ZipError.exceedsZIP32 }
        let crc = ZipCRC32.checksum(data)
        let (dosTime, dosDate) = Self.dosDateTime(date)
        var header = Data()
        header.appendLE(UInt32(0x04034b50))
        header.appendLE(UInt16(20))          // version needed
        header.appendLE(UInt16(0x0800))      // flags: UTF-8 names
        header.appendLE(UInt16(0))           // method: stored
        header.appendLE(dosTime)
        header.appendLE(dosDate)
        header.appendLE(crc)
        header.appendLE(UInt32(data.count))  // compressed
        header.appendLE(UInt32(data.count))  // uncompressed
        header.appendLE(UInt16(nameData.count))
        header.appendLE(UInt16(0))           // extra length
        header.append(nameData)
        do {
            try handle.write(contentsOf: header)
            try handle.write(contentsOf: data)
        } catch { throw ZipError.writeFailed }
        entries.append(Entry(name: nameData, crc: crc, size: UInt32(data.count), offset: offset))
        offset = UInt32(nextOffset)
        directoryBytes = nextDirectoryBytes
        fileCount += 1
    }

    /// Store a locally rendered movie without first loading the movie into
    /// memory. A seekable output lets us fill in CRC32 without a descriptor,
    /// so every entry remains compatible with the ordinary stored ZIP reader.
    func add(name:String, streaming file:URL, date:Date = Date(),
             progress:(Double) -> Void = { _ in }) throws {
        guard !finished else { throw ZipError.alreadyFinished }
        try Task.checkCancellation()
        let attrs = try FileManager.default.attributesOfItem(atPath:file.path)
        guard file.isFileURL, attrs[.type] as? FileAttributeType == .typeRegular,
              let size = (attrs[.size] as? NSNumber)?.uint64Value else { throw ZipError.cannotOpen }
        let n = Data(name.utf8)
        let nextDirectory = directoryBytes + 46 + UInt64(n.count)
        guard size <= UInt64(UInt32.max), n.count <= Int(UInt16.max), fileCount < Int(UInt16.max)
        else { throw ZipError.exceedsZIP32 }
        let nextOffset = UInt64(offset) + 30 + UInt64(n.count) + size
        guard nextOffset + nextDirectory + 22 <= UInt64(UInt32.max) else { throw ZipError.exceedsZIP32 }
        let source = try FileHandle(forReadingFrom:file)
        defer { try? source.close() }
        var header = Data()
        let (time,day) = Self.dosDateTime(date)
        header.appendLE(UInt32(0x04034b50))
        header.appendLE(UInt16(20)); header.appendLE(UInt16(0x0800)); header.appendLE(UInt16(0))
        header.appendLE(time); header.appendLE(day)
        header.appendLE(UInt32(0)) // patched once after the last chunk
        header.appendLE(UInt32(size)); header.appendLE(UInt32(size))
        header.appendLE(UInt16(n.count)); header.appendLE(UInt16(0)); header.append(n)
        var crc:UInt32 = 0xffffffff, written:UInt64 = 0
        do {
            try handle.write(contentsOf:header)
            while written < size {
                try Task.checkCancellation()
                let count = Int(min(256 * 1024,size - written))
                guard let data = try source.read(upToCount:count), !data.isEmpty else { throw ZipError.cannotOpen }
                data.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
                    for b in bytes { crc = ZipCRC32.table[Int((crc ^ UInt32(b)) & 0xff)] ^ (crc >> 8) }
                }
                try handle.write(contentsOf:data)
                written += UInt64(data.count)
                progress(Double(written) / Double(size))
            }
            try Task.checkCancellation()
            guard (try source.read(upToCount:1) ?? Data()).isEmpty else { throw ZipError.cannotOpen }
            crc ^= 0xffffffff
            var patch = Data(); patch.appendLE(crc)
            try handle.seek(toOffset:UInt64(offset) + 14)
            try handle.write(contentsOf:patch)
            try handle.seek(toOffset:nextOffset)
        } catch {
            // Roll back this entry rather than leave the central-directory
            // offsets pointing inside a cancelled movie.
            do {
                try handle.truncate(atOffset:UInt64(offset))
                try handle.seek(toOffset:UInt64(offset))
            } catch {
                finished = true; try? handle.close(); throw ZipError.writeFailed
            }
            throw error
        }
        entries.append(Entry(name:n,crc:crc,size:UInt32(size),offset:offset))
        offset = UInt32(nextOffset); directoryBytes = nextDirectory; fileCount += 1
    }

    public func finish() throws {
        guard !finished else { return }
        finished = true
        let cdStart = offset
        let cd = Self.directory(entries)
        do {
            try handle.write(contentsOf: cd)
            try handle.write(contentsOf:Self.footer(count:entries.count,size:cd.count,start:cdStart))
            try handle.close()
        } catch { throw ZipError.writeFailed }
    }

    private static func directory(_ rows:[Entry]) -> Data {
        var cd = Data()
        for e in rows {
            cd.appendLE(UInt32(0x02014b50))
            cd.appendLE(UInt16(20))   // version made by
            cd.appendLE(UInt16(20))   // version needed
            cd.appendLE(UInt16(0x0800))
            cd.appendLE(UInt16(0))    // method
            cd.appendLE(UInt16(0))    // time (not tracked per entry; fine for archives)
            cd.appendLE(UInt16(0x21)) // date 1980-01-01
            cd.appendLE(e.crc)
            cd.appendLE(e.size)
            cd.appendLE(e.size)
            cd.appendLE(UInt16(e.name.count))
            cd.appendLE(UInt16(0))    // extra
            cd.appendLE(UInt16(0))    // comment
            cd.appendLE(UInt16(0))    // disk start
            cd.appendLE(UInt16(0))    // internal attrs
            cd.appendLE(UInt32(0))    // external attrs
            cd.appendLE(e.offset)
            cd.append(e.name)
        }
        return cd
    }

    private static func footer(count:Int,size:Int,start:UInt32) -> Data {
        var footer = Data()
        footer.appendLE(UInt32(0x06054b50))
        footer.appendLE(UInt16(0)); footer.appendLE(UInt16(0))
        footer.appendLE(UInt16(count)); footer.appendLE(UInt16(count))
        footer.appendLE(UInt32(size)); footer.appendLE(start); footer.appendLE(UInt16(0))
        return footer
    }

    /// A deterministic, tiny, file-free ZIP for a generated black source.
    /// Ordinary asset and sequence archives still use the streaming writer.
    static func projectLeaf(_ json:Data) throws -> Data {
        guard !json.isEmpty, json.count <= 16_384 else { throw ZipError.exceedsZIP32 }
        let name = Data("project.json".utf8)
        let row = Entry(name:name,crc:ZipCRC32.checksum(json),size:UInt32(json.count),offset:0)
        var out = Data()
        out.appendLE(UInt32(0x04034b50)); out.appendLE(UInt16(20)); out.appendLE(UInt16(0x0800))
        out.appendLE(UInt16(0)); out.appendLE(UInt16(0)); out.appendLE(UInt16(0x21))
        out.appendLE(row.crc); out.appendLE(row.size); out.appendLE(row.size)
        out.appendLE(UInt16(name.count)); out.appendLE(UInt16(0)); out.append(name); out.append(json)
        let start = UInt32(out.count), cd = directory([row])
        out.append(cd); out.append(footer(count:1,size:cd.count,start:start))
        return out
    }

    static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        let c = Calendar(identifier: .gregorian)
        let p = c.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let y = max(1980, p.year ?? 1980), mo = p.month ?? 1, d = p.day ?? 1
        let hh = p.hour ?? 0, mm = p.minute ?? 0, ss = p.second ?? 0
        let timeBits: Int = (hh << 11) + (mm << 5) + (ss / 2)
        let dateBits: Int = ((y - 1980) << 9) + (mo << 5) + d
        let time = UInt16(max(0, min(0xFFFF, timeBits)))
        let day = UInt16(max(0, min(0xFFFF, dateBits)))
        return (time, day)
    }
}

extension Data {
    mutating func appendLE(_ v: UInt16) {
        append(UInt8(v & 0xFF)); append(UInt8(v >> 8))
    }
    mutating func appendLE(_ v: UInt32) {
        append(UInt8(v & 0xFF)); append(UInt8((v >> 8) & 0xFF)); append(UInt8((v >> 16) & 0xFF)); append(UInt8(v >> 24))
    }
}

public enum ZipCRC32 {
    static let table: [UInt32] = {
        var t: [UInt32] = []
        t.reserveCapacity(256)
        for i in 0..<256 {
            var c: UInt32 = UInt32(i)
            for _ in 0..<8 {
                if c & 1 != 0 { c = 0xEDB88320 ^ (c >> 1) } else { c = c >> 1 }
            }
            t.append(c)
        }
        return t
    }()
    public static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        for b in data { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFFFFFF
    }
}
