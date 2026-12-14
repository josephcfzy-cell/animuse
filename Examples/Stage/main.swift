import Foundation

// The input deliberately uses only the old public storyboard vocabulary.
// Identical bytes go through both releases' own parser and rendering path.
guard CommandLine.arguments.count == 3 else {
    fatalError("Expected an input storyboard JSON and output directory")
}
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let storyboard = try String(contentsOf: source, encoding: .utf8)
let timeline = try ShortFilmPrompt.parse(storyboard, requestedSeconds: 14)
precondition(timeline.character == "robot" && timeline.format == "cinema")
precondition(timeline.shots.map(\.motion) == ["walk", "tilt", "walk", "point"])
precondition(timeline.shots.map(\.look) == ["rain_night", "rain_night", "night_roof", "night_roof"])
precondition(timeline.shots.allSatisfy { $0.blocking == "left" && $0.narration.isEmpty && $0.subtitle.isEmpty })
var project = try ShortFilmDirector.project(from: timeline)
precondition(project.canvasWidth == 1920 && project.canvasHeight == 1080 && project.fps == 24)
precondition(project.duration == 14 && project.markersList.map(\.time) == [0, 5, 8, 12])
precondition(!project.layers.contains { $0.tags.contains("story-light") })

let wav = output.appendingPathComponent("LastLight.wav")
let pack = output.appendingPathComponent("LastLight.animuse-pack")
let html = output.appendingPathComponent("LastLight.preview.html")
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
