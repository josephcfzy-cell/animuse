import Foundation

// Acceptance run: use the same restricted external-storyboard parser, director,
// score generator, package codec and HTML exporter that the app uses. No cloud,
// microphone or Apple synthesizer is needed for this instrumental demo.
guard CommandLine.arguments.count == 3 else {
    fatalError("Expected an input storyboard JSON and output directory")
}
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let storyboard = try String(contentsOf: source, encoding: .utf8)
let timeline = try ShortFilmPrompt.parse(storyboard, requestedSeconds: 20)
var project = try ShortFilmDirector.project(from: timeline)
precondition(project.canvasWidth == 1920 && project.canvasHeight == 1080 && project.fps == 24)
precondition(project.duration == 20 && project.markersList.map(\.time) == [0, 4.5, 8, 12, 15.25])
precondition(project.layers.contains { $0.tags.contains("story-light") })
let wav = output.appendingPathComponent("Homeward.wav")
let pack = output.appendingPathComponent("Homeward.animuse-pack")
let html = output.appendingPathComponent("Homeward.preview.html")
let score = try ShortFilmScore.render(timeline: timeline, narration: nil)
let rate = ShortFilmAudio.sampleRate
precondition(rate == 48_000 && score.count == 2 * Int(rate * timeline.duration))
precondition(score.allSatisfy { $0.isFinite && abs($0) <= 1 } && score.contains { abs($0) > 0.015 })
try VoiceSamples.writeWAV(wav, samples: score, sampleRate: rate, channels: 2)
let pcm = try Data(contentsOf: wav)
project.audio = AudioTrack(fileName: wav.lastPathComponent, displayName: "星星回家那一夜 · 配乐与环境声", duration: project.duration)
try ProjectPack.save(project, audioURL: wav, to: pack)
let (reopened, recovered, name) = try ProjectPack.load(Data(contentsOf: pack))
precondition(reopened == project && recovered == pcm && name == wav.lastPathComponent)
let page = HTMExport.encode(project: reopened, audio: recovered, audioMime: "audio/wav",
                              options: .init(fps: reopened.fps, loops: false))
try page.write(to: html, atomically: true, encoding: .utf8)
print("Reopened and exported \(reopened.name): \(reopened.layers.count) layers, \(reopened.bones.count) bones, \(reopened.markersList.count) shots, \(Int(rate)) Hz stereo.")
