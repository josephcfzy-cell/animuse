import Foundation

/// Linux uses ffmpeg only for media decoding. Everything before and after
/// decoding (including UI transactions, watcher, pack, Pose and HTML) is shipped.
private struct TestFailure: Error, CustomStringConvertible {
    var description: String
    init(_ text: String) { description = text }
}
private func run(_ exe: String, _ args: [String]) throws -> Data {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [exe] + args
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let result = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw PortableMedia.Problem.format }
    return result
}

private let decode = PortableMediaFiles.Decoder(still: { data in
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    try data.write(to: url, options: .withoutOverwriting)
    defer { try? FileManager.default.removeItem(at: url) }
    return try run("ffmpeg", ["-nostdin","-loglevel","error","-protocol_whitelist","file,pipe","-i",url.path,
                              "-frames:v","1","-vcodec","png","-threads","1","-f","image2pipe","pipe:1"])
}, video: { url, samples in
    try (0..<samples.count).map { i in
        let t = Double(i * samples.hold) / Double(samples.fps)
        return try run("ffmpeg", ["-nostdin","-loglevel","error","-protocol_whitelist","file,pipe","-ss",String(t),"-i",url.path,
                                  "-frames:v","1","-vcodec","png","-threads","1","-f","image2pipe","pipe:1"])
    }
}, audio: { url in
    let bytes = try run("ffprobe", ["-v","error","-protocol_whitelist","file,pipe","-select_streams","a:0",
                                    "-show_entries","stream=duration","-of","csv=p=0",url.path])
    guard let seconds = Double(String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    else { throw PortableMedia.Problem.format }
    return seconds
})

@main struct MediaChecks {
    typealias PM = PortableMedia
    typealias Files = PortableMediaFiles
    static var n = 0
    static func check(_ value: Bool, _ label: String, line: Int = #line) throws {
        guard value else { throw TestFailure("FAILED \(label) at \(line)") }
        n += 1
    }
    static func rejects(_ label: String, line: Int = #line, _ body: () throws -> Void) throws {
        do { try body() } catch { n += 1; return }
        throw TestFailure("FAILED accepted \(label) at \(line)")
    }
    static func fixture(_ image: Data) throws -> (Project, UUID, UUID) {
        var project = Project(name: "Beacon")
        project.canvasWidth = 320; project.canvasHeight = 192; project.fps = 8; project.duration = 1
        let asset = Asset(name: "Plate", pngBase64: image.base64EncodedString())
        project.assets = [asset]
        var layer = Layer(name: "Matte", kind: .image, assetID: asset.id, pivot: Vec2(160,96),
                          bounds: Rect(center: Vec2(160,96), size: Vec2(320,192)))
        layer.anim.opacity.keys = [Keyframe(time: 0, value: 1),Keyframe(time: 0.75, value: 0.91)]
        project.layers = [layer]
        let frames = (0..<8).map { ImageSequence.Frame(name: "Pulse \($0)", pngBase64: image.base64EncodedString(), width: 96, height: 54) }
        let reel = ImageSequence.build(project: &project, frames: frames, fps: 8, hold: 1, name: "Light")!
        try PM.identifyVideo(reel.id, in: &project, fps: 8, hold: 1, stamp: nil)
        let i = project.layerIndex(reel.id)!
        project.layers[i].anim.x.keys = [Keyframe(time: 0, value: -80),Keyframe(time: 0.875, value: 80)]
        let cue = AudioTrack(fileName: "missing-source.wav", displayName: "Cue", duration: 1)
        project.audio = cue
        project.audioArrangement = AudioArrangement(clips: [.init(source: cue, start: 0.05, gain: 0.45, pan: 0.26,
                                                                    trimIn: 0.1, length: 0.7, fadeIn: 0.09, fadeOut: 0.1)])
        return (project, layer.id, reel.id)
    }

    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fm = FileManager.default, a = root.appendingPathComponent("A"), b = root.appendingPathComponent("B")
        let devB = root.appendingPathComponent("devB"), devC = root.appendingPathComponent("devC")
        let out = root.appendingPathComponent("out")
        func files(_ dir: URL) throws -> [String] { try fm.contentsOfDirectory(atPath: dir.path).sorted() }
        func source(_ name: String) -> URL { a.appendingPathComponent(name) }
        func bytes(_ name: String) throws -> Data { try Data(contentsOf: source(name)) }
        let renamed = try files(b).map { b.appendingPathComponent($0) }
        let dark = try bytes("empty.png"), song = try bytes("song.wav")
        let (base, plateID, reelID) = try fixture(dark)
        let original = PM.entries(in: base)
        try check(original.map(\.slot) == [1,2,3,4], "stable ordinal")
        try check(original[0].id == .image(plateID) && original[1].id == .video(reelID), "reel child dedup")
        try check(PM.fingerprint(Data("abc".utf8)).sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha abc")
        try check(PM.fingerprint(Data()).sha256 == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "sha empty")
        try check(PM.fingerprint(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)).sha256 ==
                  "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1", "sha padding")
        let png = try Files.snapshot(source("matte.png")), reel = try Files.snapshot(source("roll.mp4")), wav = try Files.snapshot(source("song.wav"))
        let p = Files.Preview(choices: zip(original,[png,reel,wav,wav]).map { Files.Choice(target: $0.0, source: $0.1) }, intent: .replace)
        let fromA = try await Files.stage(p, in: base, directory: a, decoder: decode)
        fromA.adopt()
        let saved = fromA.project
        try check(fromA.files.count == 1, "one local audio copy for two targets")
        let clean = try ProjectFile.decode(JSONEncoder().encode(saved))
        try check(clean == saved, "asset and sample identity round trip")
        try check(PM.entries(in: clean).map(\.stamp) == [png.stamp, reel.stamp, wav.stamp, wav.stamp], "SHA metadata")
        try check(!PM.summary(in: saved).contains("Cue") && !PM.summary(in: saved).contains("Matte") &&
                  !PM.summary(in: saved).contains(png.stamp.sha256) && !PM.summary(in: saved).contains(".wav"), "no private data in AI inventory")
        var proxy = clean
        for i in proxy.assets.indices { proxy.assets[i].pngBase64 = dark.base64EncodedString() }
        let proxyJSON = try JSONEncoder().encode(proxy)
        try proxyJSON.write(to: out.appendingPathComponent("01-Proxy.animuse"))
        let text = String(decoding: proxyJSON, as: UTF8.self)
        try check(!text.contains(root.path) && !text.contains("roll.mp4") && !text.contains("matte.png"), "no native source paths or names")
        try check(try files(devB).isEmpty, "destination starts offline")
        let moved = try ProjectFile.decode(proxyJSON)
        let matched = try Files.match(Array(renamed.reversed()), in: moved)
        try check(matched.choices.count == 4 && !matched.isChange, "three renamed originals -> four exact destinations")
        try check(matched.byteCount == png.bytes.count + reel.bytes.count + wav.bytes.count, "dedup byte count")
        let vm = AppModel()
        vm.documentName = moved.name; vm.project = moved
        let ticket = vm.mediaRevision
        let staged = try await Files.stage(matched, in: moved, directory: devB, decoder: decode)
        try check(staged.files.count == 1 && staged.project.audio?.fileName != moved.audio?.fileName, "new local audio name")
        try check(try vm.commitMedia(staged, at: ticket), "controller installs")
        let result = vm.project
        try check(vm.refreshes == 1 && vm.history.undoStack.count == 1 && vm.revision == 1, "one undo / master refresh")
        try check(result.audioArrangement?.clips[0].source.fileName == result.audio?.fileName, "shared master and clip destination")
        try check(result.audioArrangement?.clips[0].trimIn == 0.1 && result.audioArrangement?.clips[0].pan == 0.26, "mixer edits intact")
        try check(result.layer(reelID)?.anim == saved.layer(reelID)?.anim && result.layer(plateID)?.anim == saved.layer(plateID)?.anim, "retained all animation")
        try check(result.assets.count == 9 && Set(result.assets.map(\.pngBase64)).count == 9, "nine decoded assets")
        let children = result.layer(reelID)!.childIDs
        for i in 0..<8 {
            let pose = Pose(project: result, time: Double(i)/8)
            let visible = children.filter { pose.effectiveOpacity(result.layer($0)!) > 0.5 }
            try check(visible == [children[i]], "visible frame \(i)")
            let asset = result.assets.first { $0.id == result.layer(children[i])!.assetID }!
            let node = saved.assets.first { $0.id == saved.layer(children[i])!.assetID }!
            try check(asset.pngBase64 == node.pngBase64, "exact image \(i)")
        }
        vm.undo()
        try check(vm.project == moved && vm.refreshes == 2, "undo restores offline proxies")
        vm.redo()
        try check(vm.project == result && vm.refreshes == 3, "redo restores new media")
        let outputAudio = devB.appendingPathComponent(result.audio!.fileName)
        try check(try Data(contentsOf: outputAudio) == song, "source bytes restored")
        let pack = out.appendingPathComponent("02-Relinked.animuse-pack")
        try ProjectPack.save(result, audioURL: outputAudio, to: pack, sourceDirectory: devB)
        let reopened = try ProjectPack.stageAudio(Data(contentsOf: pack), in: devC)
        try check(reopened.files.count == 1 && reopened.project.audio?.fileName != result.audio?.fileName, "third machine new name")
        try check(PM.entries(in: reopened.project) == PM.entries(in: result), "third machine identity unchanged")
        try check(try Data(contentsOf: reopened.files[0]) == song, "third machine playable bytes")
        let html = HTMExport.encode(project: result, audio: song, audioMime: "audio/wav", options: .init(fps: 8))
        try check(html.contains("data:audio/wav;base64," + song.base64EncodedString()), "published HTML audio")
        try check(result.assets.allSatisfy { html.contains($0.pngBase64) }, "all reference frames in HTML")
        try check(!html.contains("sha256") && !html.contains(reel.stamp.sha256), "HTML content only")
        try html.write(to: out.appendingPathComponent("03-Playback.html"), atomically: true, encoding: .utf8)
        try fm.copyItem(at: b, to: out.appendingPathComponent("Originals"))
        try fm.copyItem(at: source("new.png"), to: out.appendingPathComponent("New-Plate.png"))
        try await negativeChecks(vm, devB, renamed, a)
        try await watcher(vm, a, devB, root)
        try await portable(result,a,b,devB,root)
        try await folders(result,a,devB,root)
        print("PASS PortableMedia: \(n) assertions; real PNG + 8 MP4 samples + PCM WAV, 3 renamed files / 4 targets, one undo, 3rd-device pack, HTML, foreground reload and rollback.")
    }

    @MainActor static func negativeChecks(_ vm: AppModel, _ dir: URL, _ moved: [URL], _ a: URL) async throws {
        let baseline = vm.project, items = PM.entries(in: baseline), fm = FileManager.default
        let plate = items[0], clip = items[3], video = items[1]
        func src(_ name: String) -> URL { a.appendingPathComponent(name) }
        let alternate = try Files.snapshot(src("new.png"))
        try rejects("changed bytes submitted for exact relink") { _ = try Files.preview(alternate, for: plate, intent: .exact) }
        try rejects("duplicate sources") { _ = try Files.match([moved[0],moved[0]], in: baseline) }
        try rejects("mixed selected batch with unknown") { _ = try Files.match([moved[0],src("new.png")], in: baseline) }
        try rejects("URL") { _ = try Files.snapshot(URL(string: "https://example.invalid/no-file")!) }
        try rejects("directory") { _ = try Files.snapshot(a) }
        try rejects("over budget") { _ = try Files.snapshot(src("matte.png"), remaining: 4) }
        let link = src("symlink.png")
        try fm.createSymbolicLink(at: link, withDestinationURL: src("matte.png"))
        try rejects("symlink") { _ = try Files.snapshot(link) }
        let originalFiles = try fm.contentsOfDirectory(atPath: dir.path).sorted()
        let short = try Files.snapshot(src("short.wav"))
        let shortClip = try Files.preview(short, for: clip, intent: .replace)
        do {
            let rejected = try await Files.stage(shortClip, in: baseline, directory: dir, decoder: decode)
            rejected.discard()
            throw TestFailure("short clip accepted")
        } catch PortableMedia.Problem.timeline { n += 1 }
        let invalid = Files.Preview(choices: [.init(target: clip, source: try Files.snapshot(src("alt.wav"))),
                                              .init(target: plate, source: short)], intent: .replace)
        do {
            let rejected = try await Files.stage(invalid, in: baseline, directory: dir, decoder: decode)
            rejected.discard()
            throw TestFailure("wrong media accepted")
        } catch PortableMedia.Problem.format { n += 1 }
        let alt = try Files.preview(Files.snapshot(src("alt.wav")), for: clip, intent: .replace)
        let stage = try await Files.stage(alt, in: baseline, directory: dir, decoder: decode)
        try check(stage.project.audio == baseline.audio && stage.project.audioArrangement?.needsRender == true, "clip update needs republish")
        let old = vm.mediaRevision
        vm.revision += 1
        try rejects("stale revision") { _ = try vm.commitMedia(stage, at: old) }
        let stage2 = try await Files.stage(alt, in: baseline, directory: dir, decoder: decode)
        vm.isRecording = true
        try rejects("recording busy") { _ = try vm.commitMedia(stage2, at: vm.mediaRevision) }
        vm.isRecording = false
        try check(try fm.contentsOfDirectory(atPath: dir.path).sorted() == originalFiles, "stale, format and short clips clean newly created files")
        try check(vm.project == baseline && vm.history.undoStack.count == 1, "failed edits are atomic")
        var changed = baseline
        try PM.detach(in: &changed, slot: 1)
        try check(changed.assets == baseline.assets && changed.layers[0].externalMedia == nil, "AI detach preserves source assets")
        try rejects("detached twice") { try PM.detach(in: &changed, slot: 1) }
        try rejects("negative index") { try PM.detach(in: &changed, slot: Int.min) }
        try rejects("overflowing index") { try PM.detach(in: &changed, slot: Int.max) }
        changed = baseline
        changed.layers[0].externalMedia = .init(sha256: String(repeating: "/", count: 64), bytes: 1)
        try rejects("untrusted identity") { _ = try ProjectFile.decode(JSONEncoder().encode(changed)) }
        changed = baseline
        changed.layers[0].mediaSamples = .init(fps: 0, hold: Int.max, count: 1)
        try rejects("invalid sampling metadata") { try ProjectFile.validate(changed) }
        changed = baseline
        let edit = PM.Update(entry: plate, stamp: alternate.stamp, payload: .still(alternate.bytes))
        try rejects("same target twice") { try PM.install([edit,edit], intent: .replace, in: &changed) }
        try check(changed == baseline, "duplicate transaction rollback")
        var twin = changed.layers[0]
        twin.id = UUID()
        changed.layers.append(twin)
        let twinAsset = twin.assetID
        try PM.install([edit], intent: .replace, in: &changed)
        try check(changed.layers[0].assetID != twinAsset && changed.layer(twin.id)?.assetID == twinAsset &&
                  changed.assets.contains { $0.id == twinAsset }, "copy-on-write image replacement")
        changed = baseline
        guard case .video(let id) = video.id, let i = changed.layerIndex(id) else { throw TestFailure("missing reel") }
        let first = changed.layer(id)!.childIDs[0], last = changed.layer(id)!.childIDs[7]
        let png = try Files.snapshot(src("matte.png"))
        let frames = [alternate.bytes] + Array(repeating: png.bytes, count: 7)
        let reelChange = PM.Update(entry: video, stamp: video.stamp!, payload: .reel(frames))
        changed.layers[i].childIDs.reverse()
        changed.layers[i].anim.switchIndex.keys[1].time = 0.2
        let retime = changed.layers[i].anim
        try PM.install([reelChange], intent: .exact, in: &changed)
        try check(changed.layers[i].anim == retime, "retime preserved")
        let firstID = changed.layer(first)?.assetID, lastID = changed.layer(last)?.assetID
        try check(changed.assets.first(where: { $0.id == firstID })?.pngBase64 == alternate.bytes.base64EncodedString() &&
                  changed.assets.first(where: { $0.id == lastID })?.pngBase64 == png.bytes.base64EncodedString(), "source index after reorder")
        PM.sourceEdited(firstID!, in: &changed)
        try check(changed.layers[i].externalMedia == nil, "edited reel cache no longer points at stale source")
        changed = baseline
        let child = changed.layerIndex(first)!
        changed.layers[child].sourceSample = 2
        try rejects("duplicate frame map") { try PM.install([reelChange], intent: .exact, in: &changed) }
        changed = baseline
        var reference = LinkedScene(sourceID: "ref", sourceName: "ref")
        reference.layers[UUID()] = baseline.layers[0].id
        changed.linkedScenes = [reference]
        try check(!PM.entries(in: changed).contains { $0.id == plate.id }, "read-only linked artwork hidden")
        try rejects("read-only layer") { try PM.install([edit], intent: .replace, in: &changed) }
    }

    @MainActor static func watcher(_ vm: AppModel, _ a: URL, _ directory: URL, _ root: URL) async throws {
        let original = vm.project, current = PM.entries(in: vm.project)[0]
        let other = try Data(contentsOf: a.appendingPathComponent("new.png"))
        let url = root.appendingPathComponent("watch.png")
        try FileManager.default.copyItem(at: a.appendingPathComponent("matte.png"), to: url)
        let version = try Files.version(of: url)
        vm.startMediaWatch(item: current, url: url, observed: version, directory: directory, decoder: decode, interval: 25_000_000)
        vm.isPlaying = true
        try other.write(to: url, options: .atomic)
        try await Task.sleep(nanoseconds: 100_000_000)
        try check(vm.project == original, "playback defers watch")
        vm.isPlaying = false
        for _ in 0..<200 {
            if vm.revision > 4 { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        try check(vm.project != original && PM.entries(in: vm.project)[0].stamp == PM.fingerprint(other), "real atomic replace refreshes image")
        try check(vm.history.undoLabel == "自动刷新外部媒体", "watch its own edit")
        let refreshed = vm.project
        try Data("broken".utf8).write(to: url, options: .atomic)
        for _ in 0..<200 {
            if vm.watchedMedium == nil { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        try check(vm.watchedMedium == nil && vm.project == refreshed, "bad write stops and leaves last good frame")
        vm.undo()
        try check(vm.project == original && vm.watchedMedium == nil, "undo watch and revoke")
        let snapshot = try Files.snapshot(a.appendingPathComponent("matte.png"))
        vm.startMediaWatch(item: current, url: url, observed: snapshot.version, directory: directory, decoder: decode, interval: 25_000_000)
        vm.endMediaWatch()
        try other.write(to: url, options: .atomic)
        try await Task.sleep(nanoseconds: 100_000_000)
        try check(vm.project == original, "cancelled watch cannot change project")
    }

    @MainActor static func portable(_ base:Project,_ a:URL,_ b:URL,_ local:URL,_ root:URL) async throws {
        let initial = n
        let vm = AppModel()
        vm.project = base
        vm.documentName = base.name
        let fm = FileManager.default, out = root.appendingPathComponent("out")
        let originals = try fm.contentsOfDirectory(at:b,includingPropertiesForKeys:nil)
        func src(_ name:String) -> URL { a.appendingPathComponent(name) }
        let updated = out.appendingPathComponent("Revision")
        try fm.createDirectory(at:updated,withIntermediateDirectories:false)
        let image = updated.appendingPathComponent("plate-V9.png")
        let sound = updated.appendingPathComponent("cue-17.wav")
        let video = updated.appendingPathComponent("moving-light.mp4")
        try fm.copyItem(at:src("new.png"),to:image)
        try fm.copyItem(at:src("alt.wav"),to:sound)
        try fm.copyItem(at:src("roll.mp4"),to:video)
        let set = [sound,video,image]
        let register = try Files.portable(originals,in:base,register:true)
        try check(register.choices.count == 4 && register.sources.count == 3,"name registry -> fan out to original use")
        let metadata = try await Files.stage(register,in:base,directory:local,decoder:decode)
        try check(metadata.files.isEmpty && metadata.project.assets == base.assets &&
                  metadata.project.audio?.fileName == base.audio?.fileName,"pure name registration")
        try check(try vm.commitMedia(metadata,at:vm.mediaRevision),"register transaction")
        let bound = vm.project
        let slots = PM.entries(in:bound)
        try check(slots.compactMap(\.leaf).count == 4 && Set(slots.compactMap(\.leaf)).count == 3,"registered 3 relative aliases")
        let json = try JSONEncoder().encode(bound)
        try json.write(to:out.appendingPathComponent("04-Bound.animuse"))
        let names = String(decoding:json,as:UTF8.self)
        try check(!names.contains(root.path) && !names.contains("plate-V9.png") && !names.contains("cue-17.wav") &&
                  !names.contains("moving-light.mp4"),"portable keys do not copy path or name")
        try check(!PM.summary(in:bound).contains(slots[0].leaf!) && !PM.summary(in:bound).contains("plate-V9.png") &&
                  PM.summary(in:bound).contains("可跨机按同名更新"),"bounded anonymous readback")
        let reopened = try ProjectFile.decode(json)
        try check(reopened == bound && PM.entries(in:reopened) == slots,"registration survives reopen")
        vm.undo()
        try check(vm.project == base,"one-step registration undo")
        vm.redo()
        try check(vm.project == bound,"registration redo")
        var malformed = bound
        malformed.layers[0].portableLeaf = "../x.png"
        try rejects("forged leaf") { try ProjectFile.validate(malformed) }
        malformed = bound
        try PM.detach(in:&malformed,slot:1)
        try check(malformed.layers[0].portableLeaf == nil,"detach clears mapping")
        try rejects("unlinked route") { _ = try Files.portable([image],in:malformed,register:false) }
        try rejects("unknown relative leaf") { _ = try Files.portable([src("new.png")],in:bound,register:false) }
        try rejects("duplicate leaf") { _ = try Files.portable([image,b.appendingPathComponent("plate-V9.png")],in:bound,register:false) }
        try rejects("nonoriginal registration") { _ = try Files.portable([image],in:bound,register:true) }
        try rejects("URL") { _ = try Files.portable([URL(string:"https://example.invalid/plate-V9.png")!],in:bound,register:false) }
        try rejects("empty selection") { _ = try Files.portable([],in:bound,register:false) }
        try rejects("over-limit selection") { _ = try Files.portable(Array(repeating:image,count:65),in:bound,register:false) }
        try check(try Files.leafKey(src("é.png")) == Files.leafKey(src("e\u{301}.png")),"canonical Unicode identity")
        try check(try Files.leafKey(src("A.png")) != Files.leafKey(src("a.png")),"case kept distinct")
        let refresh = try Files.portable(set,in:reopened,register:false)
        try check(refresh.isChange && refresh.choices.filter { $0.target.stamp != $0.source.stamp }.count == 3,
                  "changed background / sound master / sound clip, stable reel")
        let stage = try await Files.stage(refresh,in:reopened,directory:local,decoder:decode)
        try check(vm.project == bound && vm.history.undoStack.count == 1,"staging not committed")
        try check(try vm.commitMedia(stage,at:vm.mediaRevision),"install batch in one edit")
        let after = vm.project, moved = PM.entries(in:after)
        try check(slots.map(\.leaf) == moved.map(\.leaf),"changed versions keep relative mapping")
        try check(slots.map(\.id) == moved.map(\.id) && after.layers.map(\.anim) == base.layers.map(\.anim),"all animation retained")
        try check(after.audio?.fileName == after.audioArrangement?.clips.first?.source.fileName &&
                  after.audioArrangement?.needsRender == true,"shared audio dedup, mixer unpublished")
        let soundSource = local.appendingPathComponent(after.audio!.fileName)
        let wave = try Data(contentsOf:soundSource)
        try check(try wave == Data(contentsOf:sound),"transferred source bytes")
        let pack = out.appendingPathComponent("05-Swapped.animuse-pack")
        try ProjectPack.save(after,audioURL:soundSource,to:pack,sourceDirectory:local)
        let again = try ProjectPack.stageAudio(Data(contentsOf:pack),in:local)
        try check(PM.entries(in:again.project) == moved,"editable aliases survive pack import")
        let html = HTMExport.encode(project:again.project,audio:wave,audioMime:"audio/wav",options:.init(fps:8))
        try check(!html.contains(moved[0].leaf!) && !html.contains("plate-V9.png"),"no route digest or path in published playback")
        try html.write(to:out.appendingPathComponent("06-Swapped.html"),atomically:true,encoding:.utf8)
        vm.undo()
        try check(vm.project == bound,"batch undo preserves prior edit")
        vm.redo()
        try check(vm.project == after,"batch redo restores complete group")
        // Verify the actual foreground watcher with edit/read/reopen plus
        // concurrent changes at separate file names. Never change the fixture.
        let monitored = root.appendingPathComponent("live")
        try fm.copyItem(at:updated,to:monitored)
        let live = try fm.contentsOfDirectory(at:monitored,includingPropertiesForKeys:nil)
        let watch = try Files.portable(live,in:after,register:false)
        let liveImage = monitored.appendingPathComponent(image.lastPathComponent)
        let liveSound = monitored.appendingPathComponent(sound.lastPathComponent)
        vm.startMediaWatch(sources:watch.sources,directory:local,decoder:decode,interval:25_000_000)
        try check(vm.watchedMediaTargets.count == 4,"all targets visible")
        let before = vm.revision
        vm.isPlaying = true
        try Data(contentsOf:src("matte.png")).write(to:liveImage,options:.atomic)
        try Data(contentsOf:src("song.wav")).write(to:liveSound,options:.atomic)
        try await Task.sleep(nanoseconds:100_000_000)
        try check(vm.revision == before,"defer group while playing")
        vm.isPlaying = false
        for _ in 0..<400 where vm.revision == before { try await Task.sleep(nanoseconds:25_000_000) }
        try check(vm.revision == before + 1 && PM.entries(in:vm.project).map(\.stamp) == slots.map(\.stamp),
                  "one live refresh for two sources and three uses")
        try check(PM.entries(in:vm.project).map(\.leaf) == slots.map(\.leaf),"live update keeps aliases")
        let good = vm.project
        vm.isPlaying = true
        try Data(contentsOf:image).write(to:liveImage,options:.atomic)
        try Data("not a waveform".utf8).write(to:liveSound,options:.atomic)
        vm.isPlaying = false
        for _ in 0..<400 where vm.watchedMedium != nil { try await Task.sleep(nanoseconds:25_000_000) }
        try check(vm.watchedMediaTargets.isEmpty && vm.project == good && vm.revision == before + 1,
                  "broken sound rolls back good picture in same poll")
        vm.undo()
        try check(vm.project == after && vm.watchedMediaTargets.isEmpty,"one undo restores entire batch, no active watch")
        // Same filename below different production folders, with different
        // absolute roots on the second device. Reversing the selection and
        // swapping the content must not swap routes or follow a guessed file.
        var twin = base
        let basePlate = twin.layers[0]
        var extra = basePlate
        extra.id = UUID(); extra.order = twin.maxOrder + 1; extra.name = "Second plate"
        let input = try Files.snapshot(src("new.png"))
        let original = try Files.snapshot(src("matte.png"))
        let alternateAsset = Asset(name:"Revision",pngBase64:input.bytes.base64EncodedString())
        twin.assets.append(alternateAsset); extra.assetID = alternateAsset.id
        extra.externalMedia = input.stamp; twin.layers.append(extra)
        func variant(_ machine:String,_ shot:String,_ bytes:Data) throws -> URL {
            let folder = root.appendingPathComponent(machine).appendingPathComponent(shot).appendingPathComponent("Background")
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            let target = folder.appendingPathComponent("Day.png")
            try bytes.write(to:target); return target
        }
        let x1 = try variant("DeviceA","Shot-X",original.bytes)
        let y1 = try variant("DeviceA","Shot-Y",input.bytes)
        let x2 = try variant("MachineB","Shot-X",input.bytes)
        let y2 = try variant("MachineB","Shot-Y",original.bytes)
        let plan = try Files.portable([x1,y1],in:twin,register:true)
        try check(plan.sources.map(\.relativeLabel) == ["Shot-X/Background/Day.png","Shot-Y/Background/Day.png"],"review disambiguates, omits root")
        let boundTwins = try await Files.stage(plan,in:twin,directory:local,decoder:decode).project
        let serialized = try JSONEncoder().encode(boundTwins)
        try check(!String(decoding:serialized,as:UTF8.self).contains("Shot-X"),"folder names not persisted")
        let reloaded = try ProjectFile.decode(serialized)
        try check(reloaded.layer(basePlate.id)?.portableLeaf != reloaded.layer(extra.id)?.portableLeaf,"distinct relative aliases")
        let reselect = try Files.portable([y2,x2],in:reloaded,register:false)
        let revised = try await Files.stage(reselect,in:reloaded,directory:local,decoder:decode).project
        try check(revised.layer(basePlate.id)?.externalMedia == input.stamp &&
                  revised.layer(extra.id)?.externalMedia == original.stamp,"nested same-name update preserves destination identity")
        let single = try Files.portable([x2],in:reloaded,register:false)
        try check(single.choices.count == 1 && single.choices[0].target.id == .image(basePlate.id),"single nested revision")
        let wrong = try variant("MachineB","Shot-Z",original.bytes)
        try rejects("unregistered parent cannot bind by filename alone") { _ = try Files.portable([wrong],in:reloaded,register:false) }
        try rejects("two matching roots are ambiguous") { _ = try Files.portable([x2,x1],in:reloaded,register:false) }
        print("PASS L17 relative: two same-name Shot-X / Shot-Y Background / Day.png plates moved between roots and reversed in picker; wrong folder refused.")
        print("PASS L17 edit: registered 3 portable relative leaf digests / 4 media slots; controller updated 3 changed uses, one undo, redo.")
        print("PASS L17 reopen: JSON and self-contained pack retained all 4 mappings and every editable animation track.")
        print("PASS L17 monitor: 2 live files / 3 changed uses in 1 undo; invalid companion cancelled entire group; \(n-initial) additional checks.")
    }
    @MainActor static func folders(_ base:Project,_ src:URL,_ local:URL,_ root:URL) async throws {
        let fm = FileManager.default, out = root.appendingPathComponent("out")
        var project = base
        var plate = project.layers[0]
        plate.id = UUID(); plate.name = "Other side"; plate.order = project.maxOrder+1
        plate.anim.opacity.keys = [Keyframe(time:0,value:0),Keyframe(time:0.75,value:0.9)]
        project.layers.append(plate)
        let a = PM.Target.image(project.layers[0].id), b = PM.Target.image(plate.id)
        let clip = PM.Target.clip(project.audioArrangement!.clips[0].id)
        let source = out.appendingPathComponent("SameName")
        func write(_ root:String,_ shot:String,_ file:String) throws -> URL {
            let isAudio = file.hasSuffix("wav")
            let folder = source.appendingPathComponent(root).appendingPathComponent(shot)
                .appendingPathComponent(isAudio ? "Sound" : "Background")
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            let url = folder.appendingPathComponent(isAudio ? "Day.wav" : "Day.png")
            try fm.copyItem(at:src.appendingPathComponent(file),to:url)
            return url
        }
        let ax = try write("Initial","Shot-X","matte.png"), ay = try write("Initial","Shot-Y","matte.png")
        let sx = try write("Initial","Shot-X","song.wav"), sy = try write("Initial","Shot-Y","song.wav")
        var basket = Files.Selection()
        try basket.append([ax]); try basket.append([ay]); try basket.append([sx]); try basket.append([sy])
        try check(basket.labels == ["Shot-X/Background/Day.png","Shot-Y/Background/Day.png",
                  "Shot-X/Sound/Day.wav","Shot-Y/Sound/Day.wav"],"relative labels across separate file pickers")
        try rejects("duplicate picker") { try basket.append([sy]) }
        try rejects("nonlocal picker") { try basket.append([URL(string:"https://example.invalid/Day.png")!]) }
        try rejects("query-bearing URL") { try basket.append([URL(string:ax.absoluteString+"?password=x")!]) }
        try rejects("traversal") { try basket.append([URL(string:"file:///tmp/../tmp/Day.png")!]) }
        try check(basket.urls == [ax,ay,sx,sy],"failed add is atomic")
        try rejects("identical copies not guessed") { _ = try Files.portable(basket.urls,in:project,register:true) }
        basket.assignments = [a:0,b:1,.master:2,clip:3]
        var shortened = basket
        shortened.remove(1)
        try check(shortened.urls == [ax,sx,sy] && shortened.assignments == [a:0,.master:1,clip:2],
                  "removing one file cannot silently retarget siblings")
        try rejects("mismatched manual assignment") {
            _ = try Files.portable(basket.urls,in:project,register:true,assignments:[a:0,b:2,.master:1,clip:3])
        }
        try rejects("invalid target") {
            var poisoned = basket.assignments; poisoned[.image(UUID())] = 0
            _ = try Files.portable(basket.urls,in:project,register:true,assignments:poisoned)
        }
        try rejects("invalid negative index") {
            var poisoned = basket.assignments; poisoned[a] = -1
            _ = try Files.portable(basket.urls,in:project,register:true,assignments:poisoned)
        }
        // A previous one-name mapping may be refined only upon selecting
        // the originals together. The broad key must not shadow either shot.
        let simple = try Files.portable([ax,sx],in:project,register:true)
        let old = try await Files.stage(simple,in:project,directory:local,decoder:decode).project
        try check(Set(PM.entries(in:old).compactMap(\.leaf)).count == 2,"V1 same-leaf aliases")
        let vm = AppModel(); vm.project = old; vm.documentName = old.name
        let plan = try Files.portable(basket.urls,in:old,register:true,assignments:basket.assignments)
        try check(plan.sources.count == 4 && plan.choices.count == 4,"manual targets resolve four same-content files")
        let stage = try await Files.stage(plan,in:old,directory:local,decoder:decode)
        try check(vm.project == old && stage.files.isEmpty && stage.project.assets == old.assets,
                  "no media edit on registration review")
        try check(try vm.commitMedia(stage,at:vm.mediaRevision),"bind all four in one edit")
        let bound = vm.project
        try check(Set(PM.entries(in:bound).compactMap(\.leaf)).count == 4,"four independent nested routes")
        vm.undo(); try check(vm.project == old,"undo registration to legacy")
        vm.redo(); try check(vm.project == bound,"redo registration")
        func archive(_ project:Project,_ file:String) throws -> Project {
            let dest = out.appendingPathComponent(file+".animuse-pack")
            try ProjectPack.save(project,audioURL:local.appendingPathComponent(project.audio!.fileName),
                                 to:dest,sourceDirectory:local)
            let reopened = try ProjectPack.stageAudio(Data(contentsOf:dest),in:local)
            try check(PM.entries(in:project) == PM.entries(in:reopened.project),"all aliases and targets survive remap")
            try check(project.layers == reopened.project.layers && project.assets == reopened.project.assets,"editable album survives remap")
            let json = String(decoding:try JSONEncoder().encode(reopened.project),as:UTF8.self)
            try check(!json.contains("Shot-X") && !json.contains("Shot-Y") && !json.contains("Day.png") &&
                      !json.contains("Day.wav") && !json.contains(root.path),"paths and folder names absent")
            return reopened.project
        }
        let fresh = try archive(bound,"07-DualBound")
        let bx = try write("Revised","Shot-X","new.png"), by = try write("Revised","Shot-Y","dusk.png")
        let ux = try write("Revised","Shot-X","alt.wav"), uy = try write("Revised","Shot-Y","last.wav")
        var picked = Files.Selection()
        try picked.append([uy]); try picked.append([by]); try picked.append([ux]); try picked.append([bx])
        try rejects("cannot override a registered target while refreshing") {
            _ = try Files.portable(picked.urls,in:fresh,register:false,assignments:basket.assignments)
        }
        try rejects("do not accidentally merge two routes by one copy of identical bytes") {
            _ = try Files.portable([src.appendingPathComponent("matte.png")],in:fresh,register:true)
        }
        let repeatOne = try Files.portable([ax],in:fresh,register:true)
        try check(repeatOne.choices.map(\.target.id) == [a],"re-registering one of the same bytes leaves its peer intact")
        let revision = try Files.portable(picked.urls,in:fresh,register:false)
        let updates = try await Files.stage(revision,in:fresh,directory:local,decoder:decode)
        let editor = AppModel(); editor.project = fresh; editor.documentName = fresh.name
        try check(try editor.commitMedia(updates,at:editor.mediaRevision),"one commit after reopen")
        let edited = editor.project
        let x = try Files.snapshot(bx), y = try Files.snapshot(by), tone = try Files.snapshot(ux), rhythm = try Files.snapshot(uy)
        func stamps(_ p:Project) -> [MediaIdentity?] { [p.layers.first?.externalMedia,p.layers.last?.externalMedia,
                                                      p.audio?.externalMedia,p.audioArrangement?.clips.first?.source.externalMedia] }
        try check(stamps(edited) == [x.stamp,y.stamp,tone.stamp,rhythm.stamp],"reversed order preserves identities")
        try check(edited.layers.map(\.anim) == base.layers.map(\.anim) + [plate.anim] &&
                  edited.audioArrangement?.clips.first?.trimIn == 0.1 && edited.audioArrangement?.clips.first?.pan == 0.26,
                  "two plate animations, reel keys and local audio trim / pan preserved")
        try check(edited.audio?.fileName != edited.audioArrangement?.clips.first?.source.fileName &&
                  edited.audioArrangement?.needsRender == true,"different new audio tracks after identical placeholder")
        editor.undo(); try check(editor.project == fresh,"one undo reverts all four")
        editor.redo(); try check(editor.project == edited,"one redo restores all four")
        _ = try archive(edited,"08-DualRevised")
        let live = root.appendingPathComponent("LiveTransfer")
        try fm.copyItem(at:source.appendingPathComponent("Revised"),to:live)
        func clone(_ name:String) -> URL { live.appendingPathComponent(name) }
        let px = clone("Shot-X/Background/Day.png"), py = clone("Shot-Y/Background/Day.png")
        let wx = clone("Shot-X/Sound/Day.wav"), wy = clone("Shot-Y/Sound/Day.wav")
        let links = try Files.portable([px,py,wx,wy],in:edited,register:false)
        let before = editor.revision
        editor.isPlaying = true
        editor.startMediaWatch(sources:links.sources,directory:local,decoder:decode,interval:25_000_000)
        try check(editor.watchedMediaTargets == Set([a,b,.master,clip]),"watch exactly the four allowed targets")
        try y.bytes.write(to:px,options:.atomic); try x.bytes.write(to:py,options:.atomic)
        try rhythm.bytes.write(to:wx,options:.atomic); try tone.bytes.write(to:wy,options:.atomic)
        try await Task.sleep(nanoseconds:90_000_000)
        try check(editor.revision == before,"live nested selection deferred until playback ends")
        editor.isPlaying = false
        for _ in 0..<400 where editor.revision == before { try await Task.sleep(nanoseconds:25_000_000) }
        let good = editor.project
        try check(editor.revision == before + 1 && stamps(good) == [y.stamp,x.stamp,rhythm.stamp,tone.stamp],
                  "one foreground refresh reverses PNG and WAV versions by selected route, not fingerprint")
        _ = try archive(good,"09-DualLive")
        editor.isPlaying = true
        try x.bytes.write(to:px,options:.atomic)
        try tone.bytes.write(to:wx,options:.atomic)
        try Data("broken".utf8).write(to:wy,options:.atomic)
        let stagedFiles = try fm.contentsOfDirectory(atPath:local.path).sorted()
        editor.isPlaying = false
        for _ in 0..<400 where editor.watchedMedium != nil { try await Task.sleep(nanoseconds:25_000_000) }
        try check(editor.project == good && editor.watchedMediaTargets.isEmpty && editor.revision == before + 1,
                  "broken same-name WAV rolls back whole live sweep")
        try check(try fm.contentsOfDirectory(atPath:local.path).sorted() == stagedFiles,"failed sweep does not leave staged sound")
        editor.undo(); try check(editor.project == edited,"live transaction undo")
        print("PASS L17 EDIT: 4 separate picks, 2 identical PNG + 2 identical PCM WAV originals split explicitly, revised from another root in reverse order; live swaps and invalid peer rollback.")
        print("PASS L17 REOPEN: 07/08/09 packs retained 4 distinct relative aliases, layer IDs, animation, master and mix sources.")
    }
}
