import Foundation

// An authored fixture exercising the exact external-storyboard handoff.
// No private motion data, modified render layers, or custom soundtrack.
guard CommandLine.arguments.count == 3 else {
    fatalError("Expected an input storyboard JSON and output directory")
}
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let storyboard = try String(contentsOf: source, encoding: .utf8)
let timeline = try ShortFilmPrompt.parse(storyboard, requestedSeconds: 20)
precondition(timeline.character == "robot" && timeline.format == "cinema")
precondition(timeline.shots.map(\.motion) == ["walk", "tilt", "point", "run", "nod", "wave"])
precondition(timeline.shots.map(\.acting) == ["notice", "doubt", "notice", "resolve", "relief", "relief"])
precondition(timeline.scoreStyle == "warm" && timeline.continuity == "linked")
precondition(timeline.shots.allSatisfy { $0.look == "lighthouse_bay" && $0.blocking == "left" &&
                                      $0.narration.isEmpty && $0.subtitle.isEmpty })
var project = try ShortFilmDirector.project(from: timeline)
precondition(project.canvasWidth == 1920 && project.canvasHeight == 1080 && project.fps == 24)
precondition(project.duration == 20 && project.markersList.map(\.time) == [0, 4, 6.5, 9.5, 12.5, 15])
precondition(!project.layers.contains { $0.tags.contains("story-light") })
for tag in ["cinema-harbor", "harbor-signal", "harbor-ripples", "harbor-gulls", "harbor-ferry", "harbor-pier"] {
    let plates = project.layers.filter { $0.tags.contains(tag) }
    precondition(plates.count == 6, "Expected one \(tag) plane per shot")
    for n in 0..<960 {
        let t = Double(n)/48
        let live = plates.filter { $0.anim.opacity.value(at: t) > 0.001 }
        precondition(live.count == 1 && live[0].tags.contains("shot-\(project.markersList.filter { $0.time <= t }.count)"),
                     "Wrong exposure: \(tag), frame \(n)")
    }
}

let wav = output.appendingPathComponent("Harbor.wav")
let pack = output.appendingPathComponent("Harbor.animuse-pack")
let html = output.appendingPathComponent("Harbor.preview.html")
let score = try ShortFilmScore.render(timeline: timeline, narration: nil)
let rate = ShortFilmAudio.sampleRate
precondition(rate == 48_000 && score.count == 2 * Int(rate * timeline.duration))
precondition(score.allSatisfy { $0.isFinite && abs($0) <= 1 } && score.contains { abs($0) > 0.015 })
try VoiceSamples.writeWAV(wav, samples: score, sampleRate: rate, channels: 2)
project.audio = AudioTrack(fileName: wav.lastPathComponent, displayName: timeline.title + " · 配乐与环境声",
                           duration: project.duration)
try ProjectPack.save(project, audioURL: wav, to: pack)
let (reopened, recovered, name) = try ProjectPack.load(Data(contentsOf: pack))
let pcm = try Data(contentsOf: wav)
precondition(reopened == project && recovered == pcm && name == wav.lastPathComponent)
let page = HTMExport.encode(project: reopened, audio: recovered, audioMime: "audio/wav",
                            options: .init(fps: reopened.fps, loops: false))
try page.write(to: html, atomically: true, encoding: .utf8)
try Data(storyboard.utf8).write(to: output.appendingPathComponent(source.lastPathComponent), options: .atomic)
print("Reopened and exported \(reopened.name): \(reopened.layers.count) layers, \(reopened.bones.count) bones, \(reopened.markersList.count) shots, \(Int(rate)) Hz stereo.")
