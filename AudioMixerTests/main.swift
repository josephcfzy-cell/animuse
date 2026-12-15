import Foundation

typealias Clip = AudioArrangement.Clip
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let rate = AudioMixEngine.rate
let fm = FileManager.default
func expectFailure(_ message: String, _ action: () throws -> Void) {
    do { try action(); fatalError("unexpected success: " + message) } catch {}
}
func seconds(_ n: Int) -> Double { Double(n) / rate }
func close(_ x: Float, _ y: Float) -> Bool { abs(x - y) < 0.00001 }
func dir(_ name: String) throws -> URL {
    let folder = root.appendingPathComponent(name)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}
let original = AudioTrack(fileName: "speech.wav", displayName: "原音", duration: seconds(8))
let effects = AudioTrack(fileName: "wind.wav", displayName: "风声", duration: seconds(8))

func renderTest() throws {
    let mix = AudioArrangement(clips: [
        Clip(source: original, start: seconds(2), gain: 0.5, pan: -1, trimIn: seconds(2), length: seconds(4)),
        Clip(source: effects, start: seconds(4), gain: 1, pan: 1, fadeIn: seconds(2), fadeOut: seconds(2)),
        Clip(source: original, muted: true)
    ])
    var calls: [Range<Int>] = []
    let result = try AudioMixEngine.render(mix, duration: seconds(10)) { source, range, append in
        calls.append(range)
        let l: Float = source.fileName == original.fileName ? 0.6 : 0.2
        for _ in range { try append([l, 0.4]) }
    }
    precondition(calls == [2..<6, 0..<6])
    precondition(result.frames == 10 && result.scale == 1)
    let expected: [Float] = [0,0, 0,0, 0.3,0, 0.3,0, 0.3,0, 0.3,0.2, 0,0.4, 0,0.4, 0,0.2, 0,0]
    precondition(zip(expected, result.samples).allSatisfy { close($0, $1) })
    var overload = AudioArrangement(clips: [Clip(source: original), Clip(source: effects)])
    let high = try AudioMixEngine.render(overload, duration: seconds(8)) { _, _, append in
        try append(Array(repeating: [Float(0.75), -0.375], count: 8).flatMap { $0 })
    }
    precondition(close(high.peakBeforeLimit, 1.5) && close(high.samples[0], 0.98) && close(high.samples[1], -0.49))
    overload.clips[0].muted = true
    overload.clips[1].muted = true
    expectFailure("all muted") { _ = try AudioMixEngine.render(overload, duration: 1) { _, _, _ in fatalError() } }
    expectFailure("oversize") { _ = try AudioMixEngine.render(mix, duration: 121) { _, _, _ in fatalError() } }
    for invalid: [Float] in [[], [0.1], [0.1, 0.2], [.nan, 0], [Float](repeating: 0, count: 40)] {
        expectFailure("invalid or short decoder") {
            _ = try AudioMixEngine.render(mix, duration: 1) { _, _, append in try append(invalid) }
        }
    }
    print("PASS 48k stereo sample offsets, source trim, clipping at picture out, fades, balance, mute, gain, linked peak guard, damaged decoder")
}

func plannerTest() throws {
    var p = Project()
    p.audio = original
    p.audioArrangement = AudioArrangement(clips: [Clip(source: original)])
    let master = AudioTrack(fileName: "print.wav", displayName: "印制", duration: p.duration)
    try AudioMixEngine.publish(master, mix: p.audioArrangement!, to: &p)
    precondition(p.audioArrangement!.isPublished(in: p))
    let previous = p
    try AudioArrangement.edit(&p, clipIndex: 0, start: 0.3, gain: 0.4, muted: true, pan: 0.25)
    let edited = p
    precondition(p.audio == master && p.audioArrangement!.needsRender && p.audioArrangement!.clips[0].muted)
    expectFailure("stale output") { try AudioMixEngine.publish(master, mix: previous.audioArrangement!, to: &p) }
    for gain in [-1.0, 2.1, .nan, .infinity] {
        expectFailure("invalid gain") { try AudioArrangement.edit(&p, clipIndex: 0, gain: gain) }
    }
    expectFailure("invalid start") { try AudioArrangement.edit(&p, clipIndex: 0, start: p.duration) }
    expectFailure("invalid trim") { try AudioArrangement.edit(&p, clipIndex: 0, trimIn: 10) }
    expectFailure("arbitrary source") { try AudioArrangement.edit(&p, clipIndex: -1, start: 1) }
    precondition(edited == p)
    p.audio = effects
    expectFailure("protect changed master") { try AudioMixEngine.publish(master, mix: p.audioArrangement!, to: &p) }
    p.audioArrangement!.clips[0].source.fileName = "../outside.wav"
    expectFailure("path traversal") { try ProjectFile.validate(p) }
    p.audioArrangement!.clips = [Clip(source: original)]
    p.audioArrangement!.clips.append(p.audioArrangement!.clips[0])
    expectFailure("duplicate IDs") { try ProjectFile.validate(p) }
    p.audio = nil
    p.audioArrangement = AudioArrangement(clips:(0..<64).map { Clip(source:original,start:seconds($0*8)) })
    try ProjectFile.validate(p)
    for index in [24,63] { try AudioArrangement.edit(&p,clipIndex:index,gain:0.5) }
    let roundTrip = try ProjectFile.decode(JSONEncoder().encode(p))
    precondition(roundTrip == p)
    let output = try AudioMixEngine.render(roundTrip.audioArrangement!,duration:seconds(512)) { _,range,append in
        try append([Float](repeating:0.5,count:range.count*2))
    }
    precondition(output.frames == 512 && close(output.samples[23*16],0.5))
    precondition(close(output.samples[24*16],0.25) && close(output.samples[63*16],0.25))
    print("PASS S04: 64 clips, slots 25 and 64 edited, project reopened, 512 stereo frames")
    p.audioArrangement!.clips.append(Clip(source:original))
    expectFailure("too many clips") { try ProjectFile.validate(p) }
    print("PASS transactional AI edit, invalid bounds/IDs/paths, protected master, stale mix, pending publication")
}

func packTest(_ input: URL?, _ exported: URL?) throws {
    let audio = try dir("original")
    var project = Project(name: "多轨音频验收")
    if let input {
        let originalBytes = try Data(contentsOf: input)
        let unpacked = try ProjectPack.load(originalBytes)
        precondition(unpacked.0.audioArrangement == nil)
        project = try ProjectPack.stageAudio(originalBytes, in: audio).project
        precondition(project.audio != nil)
        let after = try Data(contentsOf: input)
        precondition(after == originalBytes)
    } else {
        project.duration = 1.5
        let samples = (0..<Int(project.duration * rate)).flatMap { i -> [Float] in
            let x = Float(0.25 * sin(2 * Double.pi * 220 * Double(i) / rate))
            return [x, -x]
        }
        try VoiceSamples.writeWAV(audio.appendingPathComponent("voice.wav"), samples: samples, sampleRate: rate, channels: 2)
        project.audio = AudioTrack(fileName: "voice.wav", displayName: "原声", duration: project.duration)
    }
    let legacy = project.audio!
    let old = audio.appendingPathComponent(legacy.fileName)
    let masterBytes = try Data(contentsOf: old)
    let sound = AudioTrack(fileName: "bell.wav", displayName: "风铃", duration: 0.35)
    let bell = audio.appendingPathComponent(sound.fileName)
    let samples = (0..<Int(sound.duration * rate)).flatMap { i -> [Float] in
        let t = Double(i) / rate
        let value = Float(0.055 * exp(-11*t) * (sin(2 * Double.pi * 987 * t) + 0.3 * sin(2 * Double.pi * 1480 * t)))
        return [value, value]
    }
    try VoiceSamples.writeWAV(bell, samples: samples, sampleRate: rate, channels: 2)
    let bellBytes = try Data(contentsOf: bell)
    var mix = AudioArrangement(clips: [
        Clip(source: legacy),
        Clip(source: sound, start: 0.3, gain: 0.8, pan: -0.35, fadeIn: 0.004, fadeOut: 0.07),
        Clip(source: sound, start: 1.1, gain: 0.5, pan: 0.45, fadeIn: 0.004, fadeOut: 0.07)
    ])
    project.audioArrangement = mix
    let unpacked = root.appendingPathComponent("before-print.animuse-pack")
    try ProjectPack.save(project, audioURL: old, to: unpacked, sourceDirectory: audio)
    let raw = try ProjectPack.loadSources(Data(contentsOf: unpacked))
    precondition(raw.audio == masterBytes && raw.sources[legacy.fileName] == masterBytes && raw.sources.count == 2)
    let pending = try ProjectPack.stageAudio(Data(contentsOf: unpacked), in: dir("pending"))
    precondition(pending.files.count == 2 && pending.project.audio?.fileName == pending.project.audioArrangement?.clips[0].source.fileName)
    func printMix(_ state: AudioArrangement, in folder: URL) throws -> AudioMixEngine.Output {
        try AudioMixEngine.render(state, duration: project.duration) { clip, range, append in
            guard let pcm = VoiceSamples.readWAV(folder.appendingPathComponent(clip.fileName), sampleRate: rate, channels: 2) else {
                throw AudioArrangement.Problem.invalidSource
            }
            for position in stride(from: range.lowerBound, to: range.upperBound, by: 4096) {
                let end = min(position + 4096, range.upperBound)
                try append(Array(pcm[(2 * position)..<(2 * end)]))
            }
        }
    }
    let output = try printMix(mix, in: audio)
    let wave = audio.appendingPathComponent("master.wav")
    try output.write(to: wave)
    let activeBytes = try Data(contentsOf: wave)
    precondition(activeBytes != masterBytes && activeBytes.count == 44 + output.frames * 4)
    try AudioMixEngine.publish(AudioTrack(fileName: wave.lastPathComponent, displayName: "混音", duration: output.duration),
                               mix: mix, to: &project)
    let package = root.appendingPathComponent("result.animuse-pack")
    try ProjectPack.save(project, audioURL: wave, to: package, sourceDirectory: audio)
    let bytes = try Data(contentsOf: package)
    let final = try ProjectPack.loadSources(bytes)
    precondition(final.project == project && final.audio == activeBytes && final.sources.count == 2)
    precondition(final.sources[legacy.fileName] == masterBytes && final.sources[sound.fileName] == bellBytes)
    let reopened = try dir("reopen")
    let staged = try ProjectPack.stageAudio(bytes, in: reopened)
    mix = staged.project.audioArrangement!
    precondition(mix.isPublished(in: staged.project) && staged.files.count == 3)
    precondition(mix.clips[1].source.fileName == mix.clips[2].source.fileName && mix.clips[0].source.fileName != legacy.fileName)
    let printedAgain = try printMix(mix, in: reopened)
    precondition(printedAgain.samples == output.samples)
    let library = DocumentLibrary(directory: try dir("documents"))
    let handle = DocumentLibrary.draft(name: staged.project.name)
    try library.save(staged.project, to: handle)
    let batch = try BatchProjectInput(library: library, id: handle.id, audioDirectory: reopened, settings: .init())
    let current = try Data(contentsOf: batch.audioURL!)
    precondition(current == activeBytes && batch.spec.hasAudio)
    ProjectStore.audioDirectory = try dir("native-import")
    let host = PackHost()
    host.importPack(from: package)
    let rolled = try fm.contentsOfDirectory(atPath: ProjectStore.audioDirectory.path)
    precondition(rolled.isEmpty && host.saved == nil)
    host.allowed = true
    host.importPack(from: package)
    let kept = try fm.contentsOfDirectory(atPath: ProjectStore.audioDirectory.path)
    precondition(kept.count == 3 && host.saved?.audioArrangement?.clips.count == 3)
    print("PASS production app import method: rollback on create failure, all 3 files retained on success")
    for (number, names) in [[String](), ["mixer/../bad.wav"], ["mixer/bell.wav", "mixer/bell.wav"]].enumerated() {
        let bad = root.appendingPathComponent("broken-\(number).animuse-pack")
        let zip = try ZipWriter(url: bad)
        try zip.add(name: "project.json", data: try JSONEncoder().encode(project))
        try zip.add(name: "audio/master.wav", data: activeBytes)
        for name in names { try zip.add(name: name, data: bellBytes) }
        try zip.finish()
        expectFailure("missing, unsafe or repeated mixer ZIP members") {
            _ = try ProjectPack.stageAudio(Data(contentsOf: bad), in: reopened)
        }
    }
    if let exported {
        try bytes.write(to: exported, options: .withoutOverwriting)
    }
    try fm.removeItem(at: bell)
    expectFailure("missing source") { try ProjectPack.save(project, audioURL: wave, to: package, sourceDirectory: audio) }
    let previous = try Data(contentsOf: package)
    precondition(previous == bytes)
    print("PASS immutable originals + duplicated stem dedup + portable pack stage/remap/reopen + exact rerender + batch master: \(output.frames) stereo frames, \(bytes.count) bytes")
}

try renderTest()
try plannerTest()
try MixerAutomationChecks.run(folder:root.appendingPathComponent("Automation"))
try packTest(CommandLine.arguments.count > 2 ? URL(fileURLWithPath: CommandLine.arguments[2]) : nil,
             CommandLine.arguments.count > 3 ? URL(fileURLWithPath: CommandLine.arguments[3]) : nil)
try MixerAutomationChecks.runStretch(folder:root.appendingPathComponent("Automation"))
