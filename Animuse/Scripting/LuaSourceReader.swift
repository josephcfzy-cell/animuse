import Foundation

/// The VM has no file access. This reader runs only after the system file
/// picker returns an explicit local choice; it never executes the text.
enum LuaSourceReader {
    static func read(_ url: URL) throws -> String {
        guard url.isFileURL, ["lua", "txt"].contains(url.pathExtension.lowercased()) else {
            throw LuaProgram.Problem("请选择本地 .lua 或 .txt 文件。")
        }
        #if canImport(Darwin)
        let accessed=url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        #endif
        try Task.checkCancellation()
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true, info.isSymbolicLink != true,
              (info.fileSize ?? 0) <= LuaProgram.maximumBytes else { throw LuaProgram.Problem.size }
        let stream=try FileHandle(forReadingFrom:url)
        defer { try? stream.close() }
        var bytes=Data()
        while bytes.count<=LuaProgram.maximumBytes {
            try Task.checkCancellation()
            guard let data=try stream.read(upToCount:min(16384,LuaProgram.maximumBytes+1-bytes.count)),
                  !data.isEmpty else { break }
            bytes.append(data)
        }
        return try LuaProgram.decodeScript(bytes)
    }
}
