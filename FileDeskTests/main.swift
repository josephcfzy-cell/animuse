import Foundation

private enum Issue:Error { case unexpected(String) }
private var passed = 0
private func ok(_ test:Bool, _ note:String) throws {
    if !test { throw Issue.unexpected(note) }
    passed += 1; print("OK: " + note)
}
private func reject(_ label:String, _ action:()throws->Void) throws {
    do { try action() } catch { try ok(true,label); return }
    throw Issue.unexpected("accepted " + label)
}
private func pcm() -> Data {
    var d = Data("RIFF".utf8)
    d.appendLE(UInt32(1636)); d.append(Data("WAVEfmt ".utf8))
    d.appendLE(UInt32(16)); d.appendLE(UInt16(1)); d.appendLE(UInt16(1))
    d.appendLE(UInt32(8000)); d.appendLE(UInt32(16000))
    d.appendLE(UInt16(2)); d.appendLE(UInt16(16)); d.append(Data("data".utf8))
    d.appendLE(UInt32(1600))
    for n in 0..<800 { d.appendLE(UInt16(n%16 < 8 ? 2400 : 0)) }
    return d
}

private func run(_ temp:URL) throws {
    let fm = FileManager.default
    let storage = FileDeskStorage(documents:temp,library:DocumentLibrary(directory:temp.appendingPathComponent("Projects")))
    let drive = temp.appendingPathComponent("FakeDrive")
    try fm.createDirectory(at:storage.audio,withIntermediateDirectories:true)
    try fm.createDirectory(at:drive,withIntermediateDirectories:true)
    let voice = AudioTrack(fileName:"独白.wav",displayName:"口播",duration:0.1)
    let audio = storage.audio.appendingPathComponent(voice.fileName)
    let samples = pcm()
    try samples.write(to:audio)
    try samples.write(to:temp.appendingPathComponent("Voice.wav"))
    var p = Project(name:"样音 · 02")
    try p.setFrameRate(numerator:30000,denominator:1001)
    p.layers = [Layer(name:"星",kind:.vector,art:VectorArt(shapes:[
        VectorShape(fillHex:"#F87450",commands:[.move(Vec2(10,5)),.line(Vec2(15,0)),.line(Vec2(8,0)),.close])
    ]))]
    p.layers[0].anim.rotation.setKey(time:p.frameClock.seconds(27),value:0.6,easing:.linear)
    p.audio = voice
    p.audioArrangement = .init(clips:[.init(source:voice),.init(source:voice,start:0.75)])
    let original = DocumentLibrary.draft(name:p.name)
    try storage.library.save(p,to:original)
    let (_,otherWindow) = try storage.library.open(id:original.id)
    var latest = p; latest.name = "他窗已保存"
    try storage.library.save(latest,to:otherWindow)
    try reject("stale window cannot write over a later save") { try storage.library.save(p,to:original) }
    let sourceSet = try storage.audioSnapshot(p)
    try ok(sourceSet.count == 1,"one source for master and two clips")
    let rescue = try storage.clone(p,audioSources:sourceSet,title:"冲突窗口救援")
    let rescued = try storage.library.open(id:rescue).0
    try ok(rescued.name == "冲突窗口救援" && rescued.layers == p.layers && rescued.audio?.fileName != voice.fileName,
           "independent rescue of stale unsaved window")
    try ok(try storage.library.open(id:original.id).0 == latest,"newer original unchanged after rescue")
    let first = try storage.makePack(p,audioSources:sourceSet)
    let second = try storage.makePack(p,audioSources:sourceSet)
    try ok(first != second,"repeated packages never overwrite")
    let data = try Data(contentsOf:first)
    try FileDeskStorage.checkArchive(data)
    try data.write(to:temp.appendingPathComponent("Archive.animuse-pack"))
    try DocumentLibrary.encoded(p).write(to:temp.appendingPathComponent("Before.animuse"))
    let restoredID = try storage.restore(first)
    let restored = try storage.library.open(id:restoredID).0
    try DocumentLibrary.encoded(restored).write(to:temp.appendingPathComponent("Restored.animuse"))
    try ok(restored.frameClock == p.frameClock && restored.layers == p.layers,"fractional time and keys restored")
    try ok(restored.audio?.fileName != voice.fileName && restored.audio?.fileName != rescued.audio?.fileName &&
           Set(restored.audioArrangement?.clips.map { $0.source.fileName } ?? []) == Set([restored.audio!.fileName]),
           "fresh audio ID and shared references remapped once")
    try samples.write(to:audio,options:.atomic)
    try reject("replaced audio rejected after preview") { _ = try storage.makePack(p,audioSources:sourceSet) }
    let again = try storage.audioSnapshot(p)
    var seen = 0
    try reject("account change during coordinated backup leaves no published or staging file") {
        _ = try storage.backup(p,audioSources:again,to:drive,accountMatches:{ seen += 1; return seen < 3 })
    }
    try ok(try fm.contentsOfDirectory(atPath:drive.path).isEmpty,"no dangling Drive writes")
    let backups = try (0..<2).map { _ in try storage.backup(p,audioSources:again,to:drive,accountMatches:{true}) }
    try ok(backups[0] != backups[1] && backups.allSatisfy { (try? ProjectPack.load(Data(contentsOf:$0)).0) == p },
           "two independent backups read through ordinary ProjectPack reader")
    let sourcesBefore = try fm.contentsOfDirectory(atPath:storage.audio.path).sorted()
    let filesBefore = storage.library.list().count
    func malformed(_ name:String, _ mutate:(inout Data)->Void) throws {
        var bad = data; mutate(&bad)
        let file = temp.appendingPathComponent("Bad.animuse-pack")
        try bad.write(to:file)
        try reject(name) { _ = try storage.restore(file) }
    }
    try malformed("corrupt audio CRC") { $0[ZipReader.u32($0,$0.count-6)-1] ^= 1 }
    try malformed("mismatched local entry name") { $0[30] ^= 1 }
    try malformed("unexpected compression rejected before codec hook") {
        let cd = ZipReader.u32($0,$0.count-6); $0[cd+10] = 8; $0[8] = 8
    }
    try malformed("hidden trailing data") { $0.append(0) }
    try malformed("truncated archive") { $0 = $0.prefix(17) }
    try malformed("overlap local record") {
        let cd = ZipReader.u32($0,$0.count-6)
        let second = cd + 46 + ZipReader.u16($0,cd+28)
        for i in 42..<46 { $0[second+i] = 0 }
    }
    let unlisted = temp.appendingPathComponent("Unknown.animuse-pack")
    let writer = try ZipWriter(url:unlisted)
    try writer.add(name:"project.json",data:DocumentLibrary.encoded(p))
    try writer.add(name:"audio/"+voice.fileName,data:samples)
    try writer.add(name:"extra",data:Data("ignore me".utf8))
    try writer.finish()
    try reject("unlisted members rejected") { _ = try storage.restore(unlisted) }
    var noMix = p; noMix.audioArrangement = nil
    let legacy = temp.appendingPathComponent("Legacy.animuse-pack")
    try ProjectPack.save(noMix,audioURL:nil,to:legacy)
    try ok(try ProjectPack.load(Data(contentsOf:legacy)).0 == noMix,"manual legacy import remains compatible")
    try reject("strict restore rejects missing master despite legacy reader") { _ = try storage.restore(legacy) }
    try ok(try fm.contentsOfDirectory(atPath:storage.audio.path).sorted() == sourcesBefore,"no audio debris after bad package")
    try ok(storage.library.list().count == filesBefore,"bad packages create no documents")
    let movie = storage.exports.appendingPathComponent("fixture.mp4")
    let payload = Data(repeating:0xCC,count:4*1024*1024+31)
    try payload.write(to:movie)
    let stamp = try storage.exportStamp(movie)
    let copy = try storage.duplicateResult(movie,matching:stamp)
    try ok(try Data(contentsOf:copy) == payload,"streamed output copy crosses four 1 MiB boundaries without byte changes")
    let link = storage.exports.appendingPathComponent("shortcut.mp4")
    try fm.createSymbolicLink(at:link,withDestinationURL:movie)
    try reject("no alias or symlink input") { _ = try storage.exportStamp(link) }
    try reject("audio storage is never an export source") { _ = try storage.exportStamp(audio) }
    let old = try fm.attributesOfItem(atPath:movie.path)[.modificationDate]!
    let fh = try FileHandle(forWritingTo:movie)
    try fh.write(contentsOf:Data([1,2,3])); try fh.close()
    try fm.setAttributes([.modificationDate:old],ofItemAtPath:movie.path)
    try reject("same-length in-place edit even after restoring mtime") { _ = try storage.duplicateResult(movie,matching:stamp) }
    try ok(try fm.contentsOfDirectory(atPath:storage.exports.path).allSatisfy { !$0.hasSuffix(".partial") },"no staging output debris")
    try fm.removeItem(at:audio)
    try fm.createSymbolicLink(at:audio,withDestinationURL:movie)
    try reject("symlink audio source rejected before copy") { _ = try storage.audioSnapshot(p) }
    let blocked = temp.appendingPathComponent("blocked")
    try Data([1]).write(to:blocked)
    let broken = FileDeskStorage(documents:temp,library:DocumentLibrary(directory:blocked))
    try reject("failure saving project after audio staging") { _ = try broken.restore(first) }
    try ok(try fm.contentsOfDirectory(atPath:storage.audio.path).sorted() == sourcesBefore,"failed project save rolls back staged audio")
}
do {
    try run(URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true))
    print("File desk storage: \(passed)/\(passed) passed. Local fake Drive only.")
} catch {
    FileHandle.standardError.write(Data("File desk storage failure: \(error)\n".utf8))
    exit(1)
}
