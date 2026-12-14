import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "short-film-demo", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let brief = "雨夜里，小机器人替迷路的星星照出回家的路。"
let draft = ShortFilmDirector.offline(brief: brief, seconds: 20)
let project = try ShortFilmDirector.project(from: draft)

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
try encoder.encode(project).write(to: output.appendingPathComponent("Robot-and-Star.animuse"), options: .atomic)
try encoder.encode(draft).write(to: output.appendingPathComponent("Robot-and-Star.storyboard.json"), options: .atomic)
let html = HTMExport.encode(project: project, audio: nil, audioMime: "audio/wav",
                            options: HTMExport.Options(fps: 15, loops: false))
try html.write(to: output.appendingPathComponent("Robot-and-Star.preview.html"), atomically: true, encoding: .utf8)
print("Saved an editable 20-second project, original storyboard, and silent browser preview.")
