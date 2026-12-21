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

extension ProjectPack {
    /// Bound decoded storage and disallow compression, duplicate or unrecognized
    /// members *before* using the common decoder on an app-written archive.
    static func storedMemberNames(_ data:Data, byteLimit:Int, memberLimit:Int) throws -> Set<String> {
        guard data.startIndex == 0, (22...byteLimit).contains(data.count) else { throw ZipReader.ZipError.corrupt("stored package") }
        let end = data.count - 22
        guard ZipReader.u32(data,end) == 0x06054b50, ZipReader.u16(data,end+20) == 0 else { throw ZipReader.ZipError.corrupt("stored package") }
        let n = ZipReader.u16(data,end+10)
        var pos = ZipReader.u32(data,end+16), remaining = data.count
        guard (1...memberLimit).contains(n) else { throw ZipReader.ZipError.corrupt("stored package") }
        var names = Set<String>()
        for _ in 0..<n {
            guard pos + 46 <= end, ZipReader.u32(data,pos) == 0x02014b50,
                  ZipReader.u16(data,pos+10) == 0 else { throw ZipReader.ZipError.corrupt("stored package") }
            let size = ZipReader.u32(data,pos+20), len = ZipReader.u16(data,pos+28)
            guard size == ZipReader.u32(data,pos+24), size > 0, size <= remaining,
                  pos+46+len <= end, let name = String(data:data[(pos+46)..<(pos+46+len)],encoding:.utf8),
                  names.insert(name).inserted, name == "project.json" || name.hasPrefix("audio/") || name.hasPrefix("mixer/")
            else { throw ZipReader.ZipError.corrupt("stored package") }
            remaining -= size
            pos += 46 + len + ZipReader.u16(data,pos+30) + ZipReader.u16(data,pos+32)
        }
        guard pos == end else { throw ZipReader.ZipError.corrupt("stored package") }
        return names
    }
}

extension FilmMaster {
    /// Embedded masters retain their original byte and member budgets.
    static func unpack(_ data: Data, in host: Project) throws -> (Project,Data?) {
        guard let names = try? ProjectPack.storedMemberNames(data,byteLimit:FilmMaster.byteLimit,memberLimit:32)
        else { throw Problem.source }
        let (p,sound,name) = try ProjectPack.load(data)
        guard p.filmMaster == nil else { throw Problem.nesting }
        guard p.frameClock == host.frameClock, p.canvasWidth == host.canvasWidth, p.canvasHeight == host.canvasHeight else { throw Problem.format }
        guard name == p.audio?.fileName, (sound == nil) == (p.audio == nil),
              names.filter({ $0.hasPrefix("audio/") }).count == (p.audio == nil ? 0 : 1) else { throw Problem.source }
        if let mix = p.audioArrangement, !mix.clips.isEmpty, !mix.isPublished(in:p) { throw Problem.mix }
        return (p,sound)
    }

    /// Metadata preflight for one explicitly selected, already embedded
    /// alternate. Never turn an authored audio filename into a URL here.
    static func soundCapacity(_ source:Int,in host:Project) throws -> Int {
        if source == 0 { return try audibleFrames(host) }
        guard let master = host.filmMaster, (1...master.sources.count).contains(source)
        else { throw Problem.source }
        let bin = master.sources[source-1]
        guard bin.hasAudio else { throw Problem.mix }
        let (clip, sound) = try unpack(bin.pack,in:host)
        guard sound != nil, try sourceFrames(clip) == bin.frames else { throw Problem.mix }
        return try audibleFrames(clip)
    }

    /// A frame preview never plays sound or opens any file outside the
    /// selected document. Stage/render preflight use the same pack validator.
    static func picture(project:Project, frame:Int) throws -> (project:Project,time:Double) {
        guard let master = project.filmMaster, let row = master.index(at:frame) else { throw Problem.range }
        let source:Project
        if row.source == 0 {
            var copy = project; copy.filmMaster = nil; source = copy
        } else {
            guard (1...master.sources.count).contains(row.source) else { throw Problem.source }
            let bin = master.sources[row.source-1]
            let (picture,sound) = try unpack(bin.pack,in:project)
            guard try FilmMaster.sourceFrames(picture) == bin.frames,
                  (sound != nil) == bin.hasAudio else { throw Problem.source }
            source = picture
        }
        guard (0..<(try FilmMaster.sourceFrames(source))).contains(row.frame) else { throw Problem.range }
        return (source,source.frameClock.seconds(row.frame))
    }

}

extension Project {
    /// Common source handles for a linked picture/sound slip. The cut's
    /// base clock also has to fit, even when both tracks use alternates.
    /// Validate the selected embedded sources, never filenames from the EDL.
    func masterSlipRange(at index:Int) throws -> ClosedRange<Int> {
        guard let m = filmMaster, m.cuts.indices.contains(index) else { throw FilmMaster.Problem.range }
        try m.validate(in:self)
        let c = m.cuts[index]
        let local = try FilmMaster.sourceFrames(self)
        func frames(_ id:Int) -> Int { id == 0 ? local : m.sources[id-1].frames }
        var sound = min(frames(c.soundSource),c.soundTake?.limit ?? frames(c.soundSource))
        let first = m.cuts.prefix(index).reduce(0) { $0+$1.count }
        let picture = try FilmMaster.picture(project:self,frame:first).project
        // Match export: an unprinted timeline is not an intentionally
        // silent source. Reuse the verified pack if both takes are linked.
        if c.gain > 0 || c.soundTake != nil {
            let track:Project
            if c.soundSource == c.pictureSource { track = picture }
            else if c.soundSource == 0 { track = self }
            else {
                let bin = m.sources[c.soundSource-1]
                let (clip, bytes) = try FilmMaster.unpack(bin.pack,in:self)
                guard try FilmMaster.sourceFrames(clip) == bin.frames, (bytes != nil) == bin.hasAudio
                else { throw FilmMaster.Problem.source }
                track = clip
            }
            if let mix = track.audioArrangement, !mix.clips.isEmpty, !mix.isPublished(in:track) {
                throw FilmMaster.Problem.mix
            }
            if c.soundTake != nil || track.audio != nil {
                sound = min(sound,try FilmMaster.audibleFrames(track))
            }
        }
        let earlier = min(1200,c.start,c.pictureStart,c.soundStart-c.lead)
        let later = min(1200,frames(c.source)-c.start-c.count,
                        frames(c.pictureSource)-c.pictureStart-c.count,
                        sound-c.soundStart-c.count-c.tail)
        // Never make a formerly padded legacy take appear to have handles.
        guard earlier >= 0, later >= 0 else { throw FilmMaster.Problem.range }
        return (-earlier)...later
    }

    /// Slip shifts the accessed source window, NOT either edit point. Both
    /// alternate take offsets are relative to start; changing them as well
    /// would silently advance an alternate a second time.
    mutating func masterSlip(at index:Int, by frames:Int) throws {
        guard frames != 0, (-1200...1200).contains(frames),
              try masterSlipRange(at:index).contains(frames) else { throw FilmMaster.Problem.range }
        try editFilmMaster { $0.cuts[index].start += frames }
    }
}

extension Project {
    /// A non-ripple, three-point overwrite. Timeline In/Out fixes the
    /// duration; one source In selects perfectly linked picture and sound.
    /// There is no public intermediate deletion or change to source media.
    mutating func masterOverwrite(_ range:Range<Int>, source:Int, start:Int) throws {
        guard let old = filmMaster, !range.isEmpty, range.lowerBound >= 0,
              range.upperBound <= old.frames, (0...old.sources.count).contains(source),
              (0..<FrameClock.maxProductionFrames).contains(start)
        else { throw FilmMaster.Problem.range }
        try old.validate(in:self)
        guard let first = old.index(at:range.lowerBound) else { throw FilmMaster.Problem.range }
        let capacity = try FilmMaster.soundCapacity(source,in:self)
        guard start < capacity, range.count <= capacity-start else { throw FilmMaster.Problem.mix }
        var cut = FilmMaster.Cut(source:source,start:start,count:range.count,scene:old.cuts[first.cut].scene)
        // Explicit linked audio requires usable source samples again on
        // export; do not reintroduce legacy silent padding after an update.
        cut.soundTake = .init(source:source,offset:0,limit:capacity)
        var draft = self
        if range.count == old.frames {
            try draft.editFilmMaster { $0.cuts = [cut] }
        } else {
            try draft.masterExtract(range)
            try draft.editFilmMaster { m in
                var cursor = 0
                var slot = 0
                while slot < m.cuts.count && cursor < range.lowerBound {
                    cursor += m.cuts[slot].count
                    slot += 1
                }
                guard cursor == range.lowerBound else { throw FilmMaster.Problem.range }
                m.cuts.insert(cut,at:slot)
            }
        }
        guard draft.filmMaster?.frames == old.frames else { throw FilmMaster.Problem.range }
        guard draft != self else { throw FilmMaster.Problem.noChange }
        self = draft
    }
}


extension Project {
    /// Ripple-insert one synchronized, already staged A/V segment at an
    /// exact *master frame*, not just an existing cut boundary. The suffix
    /// shifts intact; this does not overwrite or alter either real source.
    mutating func masterInsertSpan(before anchor:Int, source:Int, range:Range<Int>) throws {
        guard let original = filmMaster, !original.cuts.isEmpty, (0...original.frames).contains(anchor),
              (0...original.sources.count).contains(source), !range.isEmpty,
              range.lowerBound >= 0, range.upperBound <= FrameClock.maxProductionFrames
        else { throw FilmMaster.Problem.range }
        try original.validate(in:self)
        let capacity = try FilmMaster.soundCapacity(source,in:self)
        guard range.upperBound <= capacity else { throw FilmMaster.Problem.mix }

        var left = [FilmMaster.Cut](), right = [FilmMaster.Cut]()
        if anchor == 0 { right = original.cuts }
        else if anchor == original.frames { left = original.cuts }
        else {
            var a = self, b = self
            try a.masterExtract(anchor..<original.frames)
            try b.masterExtract(0..<anchor)
            guard let before = a.filmMaster, let after = b.filmMaster,
                  before.frames == anchor, after.frames == original.frames-anchor else { throw FilmMaster.Problem.range }
            left = before.cuts; right = after.cuts
        }
        guard FilmMaster.protectsSectionEdges(left,head:true,tail:false),
              FilmMaster.protectsSectionEdges(right,head:false,tail:true) else { throw FilmMaster.Problem.audio }
        guard let scene = right.first?.scene ?? left.last?.scene else { throw FilmMaster.Problem.range }
        var inserted = FilmMaster.Cut(source:source,start:range.lowerBound,count:range.count,scene:scene)
        // The common mixer verifies the decoded, locked span instead of
        // treating a genuinely short source as legacy silence.
        inserted.soundTake = .init(source:source,offset:0,limit:capacity)
        try editFilmMaster { $0.cuts = left + [inserted] + right }
    }
}


extension FilmMaster {
    static let liftGapName = "黑场（静音）"

    private static func gapProject(in host:Project) throws -> Project {
        var blank = Project(name:liftGapName)
        blank.canvasWidth = host.canvasWidth; blank.canvasHeight = host.canvasHeight
        try blank.setFrameRate(numerator:host.frameClock.numerator,denominator:host.frameClock.denominator)
        blank.duration = 3600
        blank.transparentBackground = false; blank.backgroundHex = "#000000"
        return blank
    }

    static func isLiftGap(_ source:Source,in host:Project) -> Bool {
        guard source.name == liftGapName, !source.hasAudio, source.pack.count <= 16_512,
              let expected = try? gapProject(in:host),
              let (actual,sound) = try? unpack(source.pack,in:host), sound == nil,
              let frames = try? sourceFrames(actual), frames == source.frames else { return false }
        return actual == expected
    }

    static func liftGap(in host:Project) throws -> Source {
        let blank = try gapProject(in:host)
        try ProjectFile.validate(blank)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let pack = try ZipWriter.projectLeaf(encoder.encode(blank))
        return Source(name:liftGapName,frames:try sourceFrames(blank),hasAudio:false,pack:pack)
    }
}

extension Project {
    /// Two independently addressed ranges, committed together. A rejected
    /// second range must never leave the first changed. Each uses the original
    /// master clock because lift, unlike extract, never ripples time.
    mutating func masterLift(_ ranges:[Range<Int>]) throws {
        guard (1...2).contains(ranges.count), ranges.allSatisfy({ !$0.isEmpty }),
              ranges.count == 1 || ranges[0].upperBound < ranges[1].lowerBound
        else { throw FilmMaster.Problem.range }
        var next = self
        for range in ranges { try next.masterLift(range) }
        self = next
    }

    /// Lift removes content but never time. The visible/audible gap is
    /// represented as an ordinary frozen black shot, not source 0 or an
    /// out-of-bounds/sentinel range. Older project readers see valid EDLs.
    mutating func masterLift(_ range:Range<Int>) throws {
        guard let old = filmMaster, !range.isEmpty, range.lowerBound >= 0,
              range.upperBound <= old.frames, let first = old.index(at:range.lowerBound)
        else { throw FilmMaster.Problem.range }
        try old.validate(in:self)
        var draft = self
        if range.count < old.frames { try draft.masterExtract(range) }
        try draft.editFilmMaster { m in
            let id: Int
            if let existing = m.sources.firstIndex(where:{ FilmMaster.isLiftGap($0,in:self) }) { id = existing+1 }
            else {
                m.sources.append(try FilmMaster.liftGap(in:self))
                id = m.sources.count
            }
            var blank = FilmMaster.Cut(source:id,start:0,count:range.count,scene:old.cuts[first.cut].scene)
            blank.gain = 0
            if range.count == old.frames { m.cuts = [blank]; return }
            var cursor = 0, slot = 0
            while slot < m.cuts.count && cursor < range.lowerBound { cursor += m.cuts[slot].count; slot += 1 }
            guard cursor == range.lowerBound else { throw FilmMaster.Problem.range }
            m.cuts.insert(blank,at:slot)
        }
        guard draft.filmMaster?.frames == old.frames else { throw FilmMaster.Problem.range }
        guard draft != self else { throw FilmMaster.Problem.noChange }
        self = draft
    }
}
