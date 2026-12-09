import Foundation

/// Minimal ZIP writer (method "stored", UTF-8 names). PNG/JPEG data is already compressed, so
/// a stored archive is just as small as a deflated one and needs no compression library.
public final class ZipWriter {
    private struct Entry { var name: Data; var crc: UInt32; var size: UInt32; var offset: UInt32 }
    private let handle: FileHandle
    private var entries: [Entry] = []
    private var offset: UInt32 = 0
    private var finished = false
    public private(set) var fileCount = 0

    public init(url: URL) throws {
        _ = FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let h = try? FileHandle(forWritingTo: url) else { throw ZipError.cannotOpen }
        handle = h
    }

    public enum ZipError: Error { case cannotOpen, writeFailed, alreadyFinished }

    public func add(name: String, data: Data, date: Date = Date()) throws {
        guard !finished else { throw ZipError.alreadyFinished }
        let nameData = Data(name.utf8)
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
        header.append(data)
        do {
            try handle.write(contentsOf: header)
        } catch { throw ZipError.writeFailed }
        entries.append(Entry(name: nameData, crc: crc, size: UInt32(data.count), offset: offset))
        offset += UInt32(header.count)
        fileCount += 1
    }

    public func finish() throws {
        guard !finished else { return }
        finished = true
        let cdStart = offset
        var cd = Data()
        for e in entries {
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
        do {
            try handle.write(contentsOf: cd)
            var eocd = Data()
            eocd.appendLE(UInt32(0x06054b50))
            eocd.appendLE(UInt16(0))
            eocd.appendLE(UInt16(0))
            eocd.appendLE(UInt16(entries.count))
            eocd.appendLE(UInt16(entries.count))
            eocd.appendLE(UInt32(cd.count))
            eocd.appendLE(UInt32(cdStart))
            eocd.appendLE(UInt16(0))
            try handle.write(contentsOf: eocd)
            try handle.close()
        } catch { throw ZipError.writeFailed }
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
