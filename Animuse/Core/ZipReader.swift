import Foundation

/// Minimal ZIP reader for `.animuse-pack` containers: parses the central directory, verifies CRC32,
/// returns stored entries directly and deflates method-8 entries through `ZipReader.deflateDecoder`
/// (iOS wires it to NSData's zlib; Linux tests only exercise stored entries).
public enum ZipReader {
    public struct Entry: Hashable {
        public var name: String
        public var data: Data
        public var compressedSize: Int
        public var method: Int
    }

    public enum ZipError: Error { case notZip, corrupt(String), unsupportedCompression(Int), crcMismatch(String) }

    /// Raw DEFLATE (no zlib header) decoder hook – nil means only stored entries can be read.
    public static var deflateDecoder: ((Data) -> Data?)?

    static func u16(_ d: Data, _ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 }
    static func u32(_ d: Data, _ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 | Int(d[i + 2]) << 16 | Int(d[i + 3]) << 24 }

    public static func read(_ data: Data) throws -> [Entry] {
        guard data.count >= 22 else { throw ZipError.notZip }
        // End of central directory: scan backwards for the signature.
        var eocd = -1
        let tail = max(0, data.count - 66000)
        var i = data.count - 22
        while i >= tail {
            if u32(data, i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }
        let count = u16(data, eocd + 10)
        var cdOffset = u32(data, eocd + 16)
        var out: [Entry] = []
        var nameBuf: [UInt8] = []
        for _ in 0..<count {
            guard cdOffset + 46 <= data.count, u32(data, cdOffset) == 0x02014b50 else { throw ZipError.corrupt("central directory") }
            let method = u16(data, cdOffset + 10)
            let crc = u32(data, cdOffset + 16)
            let csize = u32(data, cdOffset + 20)
            let usize = u32(data, cdOffset + 24)
            let nameLen = u16(data, cdOffset + 28), extraLen = u16(data, cdOffset + 30), commentLen = u16(data, cdOffset + 32)
            let local = u32(data, cdOffset + 42)
            nameBuf = [UInt8](data[(cdOffset + 46)..<(cdOffset + 46 + nameLen)])
            let name = String(decoding: nameBuf, as: UTF8.self)
            // Local header: skip name + extra to find the data.
            guard local + 30 <= data.count, u32(data, local) == 0x04034b50 else { throw ZipError.corrupt("local header") }
            let lName = u16(data, local + 26), lExtra = u16(data, local + 28)
            let start = local + 30 + lName + lExtra
            guard start + csize <= data.count else { throw ZipError.corrupt("data") }
            let raw = data[start..<(start + csize)]
            let content: Data
            switch method {
            case 0: content = Data(raw)
            case 8:
                guard let dec = deflateDecoder, let inflated = dec(Data(raw)) else { throw ZipError.unsupportedCompression(8) }
                content = inflated
            default: throw ZipError.unsupportedCompression(method)
            }
            guard content.count == usize || usize == 0 else { throw ZipError.corrupt("size \(name)") }
            if method == 0, ZipCRC32.checksum(content) != UInt32(truncatingIfNeeded: crc) { throw ZipError.crcMismatch(name) }
            out.append(Entry(name: name, data: content, compressedSize: csize, method: method))
            cdOffset += 46 + nameLen + extraLen + commentLen
        }
        return out
    }
}

/// `.animuse-pack`: a ZIP with `project.json` plus the audio file, so a whole project travels as one file.
public enum ProjectPack {
    public static func save(_ project: Project, audioURL: URL?, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let zip = try ZipWriter(url: url)
        try zip.add(name: "project.json", data: try JSONEncoder().encode(project))
        if let a = audioURL, let data = try? Data(contentsOf: a) {
            try zip.add(name: "audio/" + a.lastPathComponent, data: data)
        }
        try zip.finish()
    }

    /// Returns the project and the packed audio bytes (nil when the pack has none).
    public static func load(_ data: Data) throws -> (Project, Data?, String?) {
        let entries = try ZipReader.read(data)
        guard let json = entries.first(where: { $0.name == "project.json" }) else { throw ZipReader.ZipError.corrupt("project.json missing") }
        let project = try JSONDecoder().decode(Project.self, from: json.data)
        let audio = entries.first { $0.name.hasPrefix("audio/") }
        return (project, audio?.data, audio.map { String($0.name.dropFirst("audio/".count)) })
    }
}
