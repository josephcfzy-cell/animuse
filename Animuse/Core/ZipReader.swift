import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Minimal ZIP32 reader for stored entries and method-8 entries decoded by the platform hook.
public enum ZipReader {
    public struct Entry: Hashable {
        public var name: String
        public var data: Data
        public var compressedSize: Int
        public var method: Int
    }

    public enum ZipError: LocalizedError {
        case notZip, corrupt(String), unsupportedCompression(Int), crcMismatch(String)
        public var errorDescription: String? {
            switch self {
            case .notZip: return "不是有效的 ZIP 工程包。"
            case .corrupt: return "工程包不完整或内容不一致，请重新导出。"
            case .unsupportedCompression: return "不支持此工程包的压缩方式。"
            case .crcMismatch: return "工程包文件校验失败，请重新传输。"
            }
        }
    }

    /// Raw DEFLATE (no zlib header) decoder hook – nil means only stored entries can be read.
    public static var deflateDecoder: ((Data) -> Data?)?

    static func u16(_ d: Data, _ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 }
    static func u32(_ d: Data, _ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 | Int(d[i + 2]) << 16 | Int(d[i + 3]) << 24 }

    public static func read(_ bytes: Data) throws -> [Entry] {
        // ZIP offsets are relative to the first byte, even when a Data slice
        // has a nonzero startIndex.
        let data = bytes.startIndex == 0 ? bytes : Data(bytes)
        guard data.count >= 22 else { throw ZipError.notZip }
        var eocd = -1
        let tail = max(0, data.count - 22 - Int(UInt16.max))
        var i = data.count - 22
        while i >= tail {
            if u32(data, i) == 0x06054b50, i + 22 + u16(data, i + 20) == data.count { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }
        let count = u16(data, eocd + 10)
        let cdStart = u32(data, eocd + 16)
        let cdEnd = cdStart + u32(data, eocd + 12)
        guard cdEnd <= eocd, u16(data, eocd + 4) == 0, u16(data, eocd + 6) == 0,
              count == u16(data, eocd + 8) else { throw ZipError.corrupt("directory size") }
        var cdOffset = cdStart
        var out: [Entry] = []
        for _ in 0..<count {
            guard cdOffset + 46 <= cdEnd, u32(data, cdOffset) == 0x02014b50 else { throw ZipError.corrupt("central directory") }
            let method = u16(data, cdOffset + 10)
            let crc = u32(data, cdOffset + 16)
            let csize = u32(data, cdOffset + 20)
            let usize = u32(data, cdOffset + 24)
            let nameLen = u16(data, cdOffset + 28), extraLen = u16(data, cdOffset + 30), commentLen = u16(data, cdOffset + 32)
            let local = u32(data, cdOffset + 42)
            let nameStart = cdOffset + 46
            let next = nameStart + nameLen + extraLen + commentLen
            guard next <= cdEnd else { throw ZipError.corrupt("entry name") }
            let name = String(decoding: data[nameStart..<(nameStart + nameLen)], as: UTF8.self)
            guard local + 30 <= cdStart, u32(data, local) == 0x04034b50,
                  u16(data, local + 8) == method else { throw ZipError.corrupt("local header") }
            let lName = u16(data, local + 26), lExtra = u16(data, local + 28)
            let start = local + 30 + lName + lExtra
            guard start + csize <= cdStart else { throw ZipError.corrupt("data") }
            let raw = data[start..<(start + csize)]
            let content: Data
            switch method {
            case 0: content = Data(raw)
            case 8:
                guard let dec = deflateDecoder, let inflated = dec(Data(raw)) else { throw ZipError.unsupportedCompression(8) }
                content = inflated
            default: throw ZipError.unsupportedCompression(method)
            }
            guard content.count == usize else { throw ZipError.corrupt("size \(name)") }
            guard ZipCRC32.checksum(content) == UInt32(crc) else { throw ZipError.crcMismatch(name) }
            out.append(Entry(name: name, data: content, compressedSize: csize, method: method))
            cdOffset = next
        }
        return out
    }
}

/// A ZIP with project.json, its optional active soundtrack and each unique
/// editable mixer source. Publish only a complete archive by atomic rename.
public enum ProjectPack {
    public static let mixerByteLimit = 128 * 1024 * 1024
    public static func save(_ project: Project, audioURL: URL?, to url: URL, sourceDirectory: URL? = nil) throws {
        try ProjectFile.validate(project)
        let staging = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: staging) }
        let zip = try ZipWriter(url: staging)
        try zip.add(name: "project.json", data: try JSONEncoder().encode(project))
        let sources = Set((project.audioArrangement?.fileClips ?? []).map { $0.source.fileName })
        if project.audioArrangement?.clips.isEmpty == false, let master = project.audio {
            guard let audioURL, audioURL.isFileURL, audioURL.lastPathComponent == master.fileName else {
                throw AudioArrangement.Problem.invalidSource
            }
        }
        var remaining = mixerByteLimit
        if let a = audioURL {
            let data = try Data(contentsOf: a, options: .mappedIfSafe)
            if data.isEmpty, project.audioArrangement?.clips.isEmpty == false { throw AudioArrangement.Problem.invalidSource }
            try zip.add(name: "audio/" + a.lastPathComponent, data: data)
            if sources.contains(a.lastPathComponent) {
                guard data.count <= remaining, !data.isEmpty else { throw AudioArrangement.Problem.limit }
                remaining -= data.count
            }
        }
        for name in sources.sorted() where name != audioURL?.lastPathComponent {
            guard let root = sourceDirectory ?? audioURL?.deletingLastPathComponent(), root.isFileURL else {
                throw AudioArrangement.Problem.invalidSource
            }
            let file = root.appendingPathComponent(name)
            let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular else { throw AudioArrangement.Problem.invalidSource }
            guard let bytes = (attrs[.size] as? NSNumber)?.intValue, bytes > 0, bytes <= remaining else {
                throw AudioArrangement.Problem.limit
            }
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            guard data.count == bytes else { throw AudioArrangement.Problem.invalidSource }
            remaining -= data.count
            try zip.add(name: "mixer/" + name, data: data)
        }
        try zip.finish()
        guard rename(staging.path, url.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    /// Backward-compatible view for callers that only need the active soundtrack.
    public static func load(_ data: Data) throws -> (Project, Data?, String?) {
        let pack = try loadSources(data)
        return (pack.project, pack.audio, pack.audioName)
    }

    public static func loadSources(_ data: Data) throws -> (project: Project, audio: Data?, audioName: String?, sources: [String: Data]) {
        let entries = try ZipReader.read(data)
        let files = entries.filter { $0.name == "project.json" }
        guard files.count == 1, let json = files.first else { throw ZipReader.ZipError.corrupt("project.json") }
        let project = try ProjectFile.decode(json.data)
        let tracks = entries.filter { $0.name.hasPrefix("audio/") && !$0.name.hasSuffix("/") }
        let matches = tracks.filter { $0.name == "audio/" + (project.audio?.fileName ?? "") }
        let candidates = matches.isEmpty ? tracks : matches
        guard candidates.count <= 1 else { throw ZipReader.ZipError.corrupt("audio") }
        let audio = candidates.first
        let name = audio.map { String($0.name.dropFirst("audio/".count)) }
        if let name, !ProjectFile.isFileName(name) { throw ZipReader.ZipError.corrupt("audio name") }
        let required = Set((project.audioArrangement?.fileClips ?? []).map { $0.source.fileName })
        if project.audioArrangement?.clips.isEmpty == false, let master = project.audio {
            guard let audio, !audio.data.isEmpty, name == master.fileName else {
                throw AudioArrangement.Problem.invalidSource
            }
        }
        var sources = [String: Data]()
        var remaining = mixerByteLimit
        for entry in entries where entry.name.hasPrefix("mixer/") {
            let key = String(entry.name.dropFirst("mixer/".count))
            guard required.contains(key), key != name, sources[key] == nil, !entry.data.isEmpty else {
                throw ZipReader.ZipError.corrupt("mixer member")
            }
            guard entry.data.count <= remaining else { throw AudioArrangement.Problem.limit }
            remaining -= entry.data.count
            sources[key] = entry.data
        }
        if let name, let audio, required.contains(name) {
            guard audio.data.count <= remaining, !audio.data.isEmpty else { throw AudioArrangement.Problem.limit }
            sources[name] = audio.data
        }
        guard Set(sources.keys) == required else { throw AudioArrangement.Problem.invalidSource }
        return (project, audio?.data, name, sources)
    }

    /// Materialize only declared audio assets. Never use an archive path as a
    /// destination. The caller owns cleanup until createDocument commits.
    static func stageAudio(_ data: Data, in directory: URL) throws -> (project: Project, files: [URL]) {
        let pack = try loadSources(data)
        var candidate = pack.project
        var files: [URL] = [], remap: [String: String] = [:]
        var success = false
        defer { if !success { for file in files { try? FileManager.default.removeItem(at: file) } } }
        func stage(_ bytes: Data, _ original: String) throws -> String {
            if let existing = remap[original] { return existing }
            let suffix = (original as NSString).pathExtension
            let safe = suffix.isEmpty || suffix.utf8.count > 32 ? "m4a" : suffix
            let stored = UUID().uuidString + "." + safe
            let dest = directory.appendingPathComponent(stored)
            try bytes.write(to: dest, options: .withoutOverwriting)
            files.append(dest)
            remap[original] = stored
            return stored
        }
        if let audio = pack.audio, let name = pack.audioName {
            let stored = try stage(audio, name)
            if candidate.audio != nil { candidate.audio?.fileName = stored }
            else { candidate.audio = AudioTrack(fileName: stored, displayName: name, duration: 0) }
        }
        if var mix = candidate.audioArrangement {
            for i in mix.clips.indices where mix.clips[i].score == nil {
                let source = mix.clips[i].source.fileName
                guard let bytes = pack.sources[source] else { throw AudioArrangement.Problem.invalidSource }
                mix.clips[i].source.fileName = try stage(bytes, source)
            }
            if let printed = mix.printedFileName { mix.printedFileName = remap[printed] }
            candidate.audioArrangement = mix
        }
        try ProjectFile.validate(candidate)
        success = true
        return (candidate, files)
    }
}
