import Foundation

// Run from the repository root in bash:
// swiftc -swift-version 5 Animuse/Core/{Geometry,Keyframes,Project,Scene,Pose,IK,ZipReader,ZipWriter}.swift Animuse/IO/DocumentLibrary.swift StorageTests/main.swift -o /tmp/animuse-storage && /tmp/animuse-storage
// No app container, Apple frameworks, account, media library, or network required.

enum Failure: Error { case check(String) }
private var passed = 0
func check(_ condition: Bool, _ label: String) throws {
    guard condition else { throw Failure.check(label) }
    passed += 1
    print("✓ \(label)")
}

func expectsConflict(_ label: String, operation: () throws -> Void) throws {
    do {
        try operation()
        throw Failure.check(label)
    } catch DocumentLibrary.LibraryError.conflict { try check(true, label) }
}

func silence() -> Data {
    // One tenth of a second of real, mono 8 kHz / 16-bit PCM.
    let pcm = Data(repeating: 0, count: 1600)
    var wav = Data("RIFF".utf8)
    wav.appendLE(UInt32(36 + pcm.count)); wav.append(Data("WAVEfmt ".utf8))
    wav.appendLE(UInt32(16)); wav.appendLE(UInt16(1)); wav.appendLE(UInt16(1))
    wav.appendLE(UInt32(8000)); wav.appendLE(UInt32(16000))
    wav.appendLE(UInt16(2)); wav.appendLE(UInt16(16)); wav.append(Data("data".utf8))
    wav.appendLE(UInt32(pcm.count)); wav.append(pcm)
    return wav
}

func run() throws {
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.appendingPathComponent("AnimuseStorage-\(UUID())", isDirectory: true)
    try fm.createDirectory(at: temp, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: temp) }
    let docs = temp.appendingPathComponent("Projects", isDirectory: true)
    let library = DocumentLibrary(directory: docs)
    let audioURL = temp.appendingPathComponent("配音.wav")
    try silence().write(to: audioURL)
    try check(DocumentLibrary.audioURL(fileName: "配音.wav", in: temp) == audioURL, "resolve existing relative audio")
    try check(DocumentLibrary.audioURL(fileName: "尚未下载.wav", in: temp) == nil, "missing audio remains unresolved")

    var p = Project(name: "夜色 01")
    p.bones = [Bone(name: "腕")]
    p.layers = [Layer(name: "角色", kind: .group, boundBoneIDs: [p.bones[0].id])]
    p.layers[0].anim.rotation.setKey(time: 1.5, value: 25, easing: .easeInOut)
    p.audio = AudioTrack(fileName: audioURL.lastPathComponent, displayName: "配音", duration: 0.1)
    p.markers = [Marker(time: 1.5, name: "切换")]
    p.backgroundGradient = .night
    let bytes = try DocumentLibrary.encoded(p)
    try check(try ProjectFile.decode(bytes) == p, "v1 project retains IDs, keyframes, markers and gradient")

    // A compatible v1 fixture with the later opt-in switches absent.
    guard var v1 = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          var bones = v1["bones"] as? [[String: Any]], var camera = v1["camera"] as? [String: Any] else {
        throw Failure.check("build compatibility fixture")
    }
    bones[0].removeValue(forKey: "isIKTarget")
    camera.removeValue(forKey: "useTrackCenter")
    v1["bones"] = bones; v1["camera"] = camera
    let old = try JSONSerialization.data(withJSONObject: v1)
    try check(try ProjectFile.decode(old) == p, "absent v1 opt-in switches default to off")
    p.camera.useTrackCenter = true
    p.bones[0].isIKTarget = true
    try check(try ProjectFile.decode(DocumentLibrary.encoded(p)) == p, "explicit opt-in switches round-trip")

    let original = DocumentLibrary.draft(name: p.name)
    try library.save(p, to: original)
    let (restored, secondWindow) = try library.open(id: original.id)
    try check(restored == p, "new project reopens unchanged")
    var edited = p
    edited.fps = 24
    library.enqueueSave(edited, to: original) { _ in }
    try check(try library.open(id: original.id).0 == edited, "queued autosave precedes the next open")
    try expectsConflict("second window cannot overwrite a newer revision") {
        try library.save(p, to: secondWindow)
    }
    var latest = edited
    latest.duration = 6
    library.enqueueSave(edited, to: original) { _ in }
    try library.save(latest, to: original)
    try check(try library.open(id: original.id).0 == latest, "foreground save wins over earlier autosave")
    let (renamed, handle) = try library.rename(original, project: latest, to: "  新片名  ")
    try check(renamed.name == "新片名" && renamed.duration == 6, "rename uses editor snapshot and trims title")
    try check(try library.open(id: handle.id).0 == renamed, "renamed title persists in JSON")
    try check(library.list().map(\.name) == ["新片名"], "library lists the new name exactly once")
    try expectsConflict("an old queued snapshot cannot recreate the prior filename") {
        try library.save(p, to: original)
    }

    var copy = renamed
    copy.name += " 副本"
    let duplicate = DocumentLibrary.draft(name: copy.name)
    try library.save(copy, to: duplicate)
    try check(try library.open(id: duplicate.id).0 == copy, "duplicated project reopens under its own name")
    try library.delete(id: handle.id, matching: handle)
    try expectsConflict("a stale editor cannot resurrect a deleted file") {
        try library.save(renamed, to: handle)
    }
    try check(library.list().map(\.id) == [duplicate.id], "deletion preserves the other document")
    let longTitle = String(repeating: "花🌷", count: 64)
    let longHandle = DocumentLibrary.draft(name: longTitle)
    var longProject = Project(name: longTitle)
    longProject.layers = copy.layers; longProject.bones = copy.bones
    try library.save(longProject, to: longHandle)
    try check(try library.open(id: longHandle.id).0.name == longTitle, "long Unicode title is preserved independently of filename")
    let external = docs.appendingPathComponent("My older artwork.animuse")
    try bytes.write(to: external)
    try check(library.list().contains { $0.name == "My older artwork" }, "legacy non-UUID filename is not truncated")

    let output = DocumentLibrary.copyDestination(in: temp, suggestedName: "备份", extension: "animuse-pack")
    try ProjectPack.save(copy, audioURL: audioURL, to: output)
    let packed = try Data(contentsOf: output)
    let (result, audio, name) = try ProjectPack.load(packed)
    try check(result == copy && audio == silence() && name == "配音.wav", "pack preserves project and real WAV bytes")
    let next = DocumentLibrary.copyDestination(in: temp, suggestedName: "备份", extension: "animuse-pack")
    try check(next != output, "repeated backups do not overwrite each other")
    let legacyName = DocumentLibrary.copyDestination(in: temp, suggestedName: "autosave", extension: "animuse")
    try check(legacyName.lastPathComponent != "autosave.animuse", "share copy cannot alias legacy recovery file")
    do {
        try ProjectPack.save(copy, audioURL: temp.appendingPathComponent("尚未下载.wav"), to: output)
        throw Failure.check("missing source audio must be reported")
    } catch let error as CocoaError {
        try check(error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile, "missing source audio surfaces file error")
    }
    try check(try Data(contentsOf: output) == packed, "failed pack save leaves previous archive intact")
    try ProjectPack.save(copy, audioURL: nil, to: output)
    let (withoutTrack, optionalAudio, _) = try ProjectPack.load(Data(contentsOf: output))
    try check(withoutTrack == copy && optionalAudio == nil, "legacy pack without embedded audio remains readable")
    try check(try fm.contentsOfDirectory(atPath: temp.path).allSatisfy { !$0.hasSuffix(".tmp") }, "temporary archive cleanup")
}

do {
    try run()
    print("Animuse Storage: \(passed) checks passed")
} catch {
    FileHandle.standardError.write(Data("Storage failure: \(error)\n".utf8))
    exit(1)
}
