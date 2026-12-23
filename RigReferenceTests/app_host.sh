#!/usr/bin/env bash
set -euo pipefail
# Extract only actual platform-independent editor code. In particular, the
# project didSet is real code (not a host that proactively calls refresh).
python3 - <<'PY'
from pathlib import Path
s = Path('Animuse/App/AppModel.swift').read_text()
def clip(begin,end):
    first=s.index(begin)
    last=s.index(end,first)
    return s[first:last]
print('import Foundation')
print(clip('enum Selection:', '\n}\n')+'\n}')
print(r'''
enum ProjectStore {
    static let library = DocumentLibrary(directory:FileManager.default.temporaryDirectory
        .appendingPathComponent("AnimuseRigRefHarness"))
}
// Minimal stand-ins for AppModel members the extracted project didSet touches
// (Animuse/App/AppModel.swift: Renderer is the Metal host, replaced here).
final class Renderer {
    static func make() -> Renderer? { Renderer() }
    func projectDidChange() {}
}
struct FilmDubbingHold {}
@MainActor final class AppModel {
    struct Production { var hasDrawingHold = false }
    var docID: String?
    var documentEpoch = UUID(), filmConfigurationID = UUID(), audioRequestID = UUID()
    var revision = 0
    var filmAgent = Production()
    var selection = Selection.none
    var currentTime = 0.0
    var history = History()
    var selectedKeys = Set<TimelineKey>()
    var selectedMarker: UUID?
    var portableMediaBusy = false
    var toast = ""
    var isPlaying = false
    var documentName: String { project.name }
    init() { self.project = Project() }
    func changed() { revision += 1 }
    func pause() { isPlaying = false }
    func showToast(_ text: String, error: Bool = false) { toast = text }
    func selectLayer(_ id: UUID?) { selection = id.map(Selection.layer) ?? .none }
    func endMediaWatch() {}
    func attachAudioPlayer() {}
    func startAudioPlayback() {}
    func scrub(to time:Double) { currentTime = min(project.duration,max(0,time)) }
    private var poseCache: (key: Int, time: Double, pose: Pose)?
    let renderer = Renderer.make()
    var filmDubbingHold: FilmDubbingHold?
''')
print(clip('    private var synchronizingLiveRigs','    @Published var currentTime').replace('@Published ', ''))
print(clip('    func mutate(label:', '    // MARK: - Copy / paste'))
print('}')
PY
