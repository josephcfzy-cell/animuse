import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// The only writable roots are supplied by the application (or by a test
/// sandbox). The user-picked restore URL is strictly read-only.
struct FileDeskStorage {
    enum Problem: LocalizedError {
        case missing, changed, busy, limit, pack, cloud, window, failed
        var errorDescription: String? {
            switch self {
            case .missing: return "没有可用的导出结果，或工程缺少本机音频。请先检查文件。"
            case .changed: return "工程、音源或导出任务已改变。请重新核对，未覆盖任何原件。"
            case .busy: return "请先结束正在进行的录制、生成或导出任务。"
            case .limit: return "本机副本支持至多 128 MiB 的音源和 256 MiB 的工程包。请先分卷或精简素材。"
            case .pack: return "请使用 Animuse 生成、包含全部音源且校验通过的工程包。"
            case .cloud: return "iCloud 云盘当前不可用或账户已更改。请检查登录和应用权限。"
            case .window: return "这个设备或窗口不支持多窗口。你仍可以复制当前工程。"
            case .failed: return "操作未完成。请检查文件可用性、权限和剩余空间。"
            }
        }
    }

    /// Includes change time so even an in-place edit preserving length and
    /// restoring the modification date invalidates the proposed operation.
    struct Stamp: Equatable {
        var size: Int
        var inode: UInt64
        var device: UInt64
        var changed: Int
        var nanos: Int
    }
    let documents: URL
    let library: DocumentLibrary
    var audio: URL { documents.appendingPathComponent("Audio",isDirectory:true) }
    var exports: URL { documents.appendingPathComponent("Exports",isDirectory:true) }
    static let limit = 256 * 1024 * 1024

    private static func fileStamp(_ value:stat) throws -> Stamp {
        guard value.st_mode & S_IFMT == S_IFREG, let size = Int(exactly:value.st_size), size > 0 else { throw Problem.missing }
        #if canImport(Darwin)
        let t = value.st_ctimespec
        #else
        let t = value.st_ctim
        #endif
        return .init(size:size,inode:UInt64(value.st_ino),device:UInt64(truncatingIfNeeded:value.st_dev),
                     changed:Int(t.tv_sec),nanos:Int(t.tv_nsec))
    }
    static func stamp(_ url:URL) throws -> Stamp {
        var value = stat()
        guard url.isFileURL, lstat(url.path,&value) == 0 else { throw Problem.missing }
        return try fileStamp(value)
    }
    private static func directory(_ url:URL, create:Bool) throws {
        guard url.isFileURL else { throw Problem.missing }
        if create { try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true) }
        var value = stat()
        guard lstat(url.path,&value) == 0, value.st_mode & S_IFMT == S_IFDIR else { throw Problem.missing }
    }

    func audioSnapshot(_ p:Project) throws -> [String:Stamp] {
        var names = Set((p.audioArrangement?.fileClips ?? []).map { $0.source.fileName })
        if let track = p.audio { names.insert(track.fileName) }
        if !names.isEmpty { try Self.directory(audio,create:false) }
        var left = ProjectPack.mixerByteLimit
        var result = [String:Stamp]()
        for name in names {
            guard ProjectFile.isFileName(name), name.utf8.count <= 255 else { throw Problem.missing }
            let signature = try Self.stamp(audio.appendingPathComponent(name))
            guard signature.size <= left else { throw Problem.limit }
            left -= signature.size
            result[name] = signature
        }
        return result
    }

    /// ExportResult is an app-owned opaque reference, not a path from the
    /// planner. Do not accept raw Projects/, Audio/, arbitrary URLs or symlinks.
    func exportStamp(_ url:URL) throws -> Stamp {
        let parent = url.deletingLastPathComponent().standardizedFileURL
        let ext = url.pathExtension.lowercased()
        let direct = parent.path == documents.standardizedFileURL.path && ["animuse","animuse-pack"].contains(ext)
        let exported = parent.path == exports.standardizedFileURL.path &&
            ["mp4","mov","m4a","wav","aac","gif","apng","webp","png","jpg","jpeg","bmp","tga","tiff","svg","psd","exr","html","zip","animuse-pack","animuse"].contains(ext)
        guard url.isFileURL, direct || exported, !url.lastPathComponent.hasPrefix(".") else { throw Problem.missing }
        try Self.directory(parent,create:false)
        return try Self.stamp(url)
    }

    private static func stream(_ url:URL, matching stamp:Stamp, consume:(Data)throws->Void) throws {
        let fd = open(url.path,O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw Problem.changed }
        let file = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? file.close() }
        func check() throws {
            var value = stat()
            guard fstat(fd,&value) == 0, try fileStamp(value) == stamp, try Self.stamp(url) == stamp else { throw Problem.changed }
        }
        try check()
        var remaining = stamp.size
        while remaining > 0 {
            try Task.checkCancellation()
            guard let part = try file.read(upToCount:min(remaining,1 << 20)), !part.isEmpty else { throw Problem.changed }
            try consume(part); remaining -= part.count
        }
        try check()
    }

    private static func bytes(_ url:URL, matching stamp:Stamp) throws -> Data {
        guard stamp.size <= limit else { throw Problem.limit }
        var result = Data()
        result.reserveCapacity(stamp.size)
        try stream(url,matching:stamp) { result.append($0) }
        return result
    }

    private func fresh(_ ext:String) throws -> URL {
        try Self.directory(exports,create:true)
        return exports.appendingPathComponent("Animuse-" + UUID().uuidString + "." + ext)
    }

    /// Stream big movie copies, check the original again before publication.
    /// No replacement option; existing output and its source are never changed.
    func duplicateResult(_ source:URL, matching original:Stamp) throws -> URL {
        guard try exportStamp(source) == original else { throw Problem.changed }
        let destination = try fresh(source.pathExtension)
        let stage = exports.appendingPathComponent("." + UUID().uuidString + ".partial")
        try Data().write(to:stage,options:.withoutOverwriting)
        defer { try? FileManager.default.removeItem(at:stage) }
        let handle = try FileHandle(forWritingTo:stage)
        do {
            try Self.stream(source,matching:original) { try handle.write(contentsOf:$0) }
            try handle.close()
        } catch { try? handle.close(); throw error }
        guard try Self.stamp(stage).size == original.size, try exportStamp(source) == original else { throw Problem.changed }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at:stage,to:destination)
        return destination
    }

    /// Read each audio source once from a pinned descriptor. This also avoids
    /// packaging a different recording in a race with a replacement or relink.
    func makePack(_ p:Project, audioSources:[String:Stamp]) throws -> URL {
        guard try audioSnapshot(p) == audioSources else { throw Problem.changed }
        let encoded = try DocumentLibrary.encoded(p)
        let audioBytes = audioSources.values.reduce(0) { $0 + $1.size }
        guard encoded.count <= Self.limit - audioBytes - 65536 else { throw Problem.limit }
        let destination = try fresh("animuse-pack")
        let stage = exports.appendingPathComponent("." + UUID().uuidString + ".partial")
        defer { try? FileManager.default.removeItem(at:stage) }
        let writer = try ZipWriter(url:stage)
        try writer.add(name:"project.json",data:encoded)
        for name in audioSources.keys.sorted() {
            guard let source = audioSources[name] else { throw Problem.missing }
            let payload = try Self.bytes(audio.appendingPathComponent(name), matching:source)
            let prefix = p.audio?.fileName == name ? "audio/" : "mixer/"
            try writer.add(name:prefix+name,data:payload)
        }
        try writer.finish()
        guard try audioSnapshot(p) == audioSources else { throw Problem.changed }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at:stage,to:destination)
        return destination
    }

    /// Restrict the reviewed restore path to Animuse's own ZIP32 stored
    /// format. Reject overlaps, hidden payloads and compressed entries BEFORE
    /// invoking a decoder. The traditional manual importer stays compatible.
    static func checkArchive(_ d:Data) throws { _ = try verifiedProject(d) }
    private static func verifiedProject(_ d:Data) throws -> Project {
        guard d.startIndex == 0, d.count >= 22, d.count <= limit else { throw Problem.pack }
        let end = d.count - 22, n = ZipReader.u16(d,end+10)
        let cd = ZipReader.u32(d,end+16)
        guard ZipReader.u32(d,end) == 0x06054b50, ZipReader.u16(d,end+20) == 0,
              n > 0, n <= AudioArrangement.maximumClips + 2, cd + ZipReader.u32(d,end+12) == end else { throw Problem.pack }
        var at = cd, local = 0, names = Set<String>()
        for _ in 0..<n {
            guard at + 46 <= end, ZipReader.u32(d,at) == 0x02014b50, ZipReader.u16(d,at+10) == 0,
                  ZipReader.u16(d,at+8) == 0x0800, ZipReader.u32(d,at+42) == local,
                  local + 30 <= cd, ZipReader.u32(d,local) == 0x04034b50, ZipReader.u16(d,local+8) == 0,
                  ZipReader.u16(d,local+6) == 0x0800 else { throw Problem.pack }
            let length = ZipReader.u16(d,at+28), size = ZipReader.u32(d,at+20)
            guard (1...264).contains(length), size > 0,
                  at + 46 + length <= end, local + 30 + length + size <= cd,
                  ZipReader.u16(d,at+30) == 0, ZipReader.u16(d,at+32) == 0,
                  ZipReader.u16(d,local+26) == length, ZipReader.u16(d,local+28) == 0,
                  ZipReader.u32(d,at+24) == size, ZipReader.u32(d,local+18) == size,
                  ZipReader.u32(d,local+22) == size, ZipReader.u32(d,local+14) == ZipReader.u32(d,at+16),
                  d[local+30..<local+30+length] == d[at+46..<at+46+length],
                  let name = String(data:d[at+46..<at+46+length],encoding:.utf8), names.insert(name).inserted
            else { throw Problem.pack }
            local += 30 + length + size; at += 46 + length
        }
        guard at == end, local == cd else { throw Problem.pack }
        let decoded = try ProjectPack.loadSources(d)
        guard decoded.audioName == decoded.project.audio?.fileName else { throw Problem.pack }
        var expected:Set<String> = ["project.json"]
        if let audio = decoded.audioName { expected.insert("audio/"+audio) }
        let mixer = decoded.sources.filter { $0.key != decoded.audioName }
        for (name,_) in mixer { expected.insert("mixer/"+name) }
        let volume = mixer.values.reduce(decoded.audio?.count ?? 0) { $0+$1.count }
        guard expected == names, volume <= ProjectPack.mixerByteLimit else { throw Problem.pack }
        return decoded.project
    }

    /// Read bytes once under the picker grant and retain the decoded snapshot
    /// only. Never restore, stage audio, write to disk or reopen at approval.
    static func celSource(_ url:URL) throws -> Project {
        do {
            let p = try verifiedProject(importBytes(url))
            guard p.layers.contains(where:CelExposure.isTrack) else { throw CelExposure.TransferProblem.missing }
            return p
        } catch let e as CelExposure.TransferProblem { throw e }
        catch let e as Problem { throw e }
        catch { throw Problem.pack }
    }

    private static func importBytes(_ url:URL) throws -> Data {
        guard url.isFileURL, url.pathExtension.lowercased() == "animuse-pack" else { throw Problem.pack }
        #if canImport(Darwin)
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var coordinationError:NSError?, response:Result<Data,Error>?
        NSFileCoordinator(filePresenter:nil).coordinate(readingItemAt:url,options:.withoutChanges,error:&coordinationError) { file in
            response = Result {
                if NSFileVersion.unresolvedConflictVersionsOfItem(at:file)?.isEmpty == false { throw Problem.changed }
                return try Self.bytes(file,matching:Self.stamp(file))
            }
        }
        guard coordinationError == nil, let response else { throw Problem.pack }
        return try response.get()
        #else
        return try Self.bytes(url,matching:Self.stamp(url))
        #endif
    }

    /// Fresh document and fresh audio identifiers; leave the active handle,
    /// stale or not, untouched. Never auto-sync a local rescue copy.
    func restore(_ url:URL, title:String? = nil) throws -> String {
        let data = try Self.importBytes(url)
        try Self.checkArchive(data)
        try Self.directory(audio,create:true)
        let staged = try ProjectPack.stageAudio(data,in:audio)
        var success = false
        defer { if !success { for source in staged.files { try? FileManager.default.removeItem(at:source) } } }
        var p = staged.project
        p.name = title ?? (DocumentLibrary.safeStem(p.name) + " 恢复副本")
        let handle = DocumentLibrary.draft(name:p.name)
        try Task.checkCancellation()
        try library.save(p,to:handle)
        success = true
        return handle.id
    }

    func clone(_ p:Project, audioSources:[String:Stamp], title:String) throws -> String {
        let temporary = try makePack(p,audioSources:audioSources)
        defer { try? FileManager.default.removeItem(at:temporary) }
        return try restore(temporary,title:title)
    }

    /// A cloud archive is a *new* immutable leaf, never the original project
    /// or an earlier archive. Coordination only confirms a local Drive write.
    func backup(_ p:Project, audioSources:[String:Stamp], to directory:URL,
                accountMatches:() -> Bool) throws -> URL {
        guard accountMatches() else { throw Problem.cloud }
        try Self.directory(directory,create:false)
        let source = try makePack(p,audioSources:audioSources)
        defer { try? FileManager.default.removeItem(at:source) }
        let url = directory.appendingPathComponent(source.lastPathComponent)
        func publish(_ target:URL) throws {
            guard accountMatches() else { throw Problem.cloud }
            try Task.checkCancellation()
            let tmp = target.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString + ".partial")
            defer { try? FileManager.default.removeItem(at:tmp) }
            try FileManager.default.copyItem(at:source,to:tmp)
            guard accountMatches(), try Self.stamp(tmp).size == Self.stamp(source).size else { throw Problem.cloud }
            try FileManager.default.moveItem(at:tmp,to:target)
        }
        #if canImport(Darwin)
        var coordinationError:NSError?, response:Result<Void,Error>?
        NSFileCoordinator(filePresenter:nil).coordinate(writingItemAt:url,options:[],error:&coordinationError) { file in
            response = Result {
                if NSFileVersion.unresolvedConflictVersionsOfItem(at:file)?.isEmpty == false { throw Problem.changed }
                try publish(file)
            }
        }
        guard coordinationError == nil, let response else { throw Problem.cloud }
        try response.get()
        #else
        try publish(url)
        #endif
        return url
    }
}
