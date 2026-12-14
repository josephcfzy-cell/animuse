// AppModel.mutate is extracted from production by run.sh. Every inspector
// operation below uses the same transaction as the native controls.
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var assertions = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    guard ok else { fatalError("\(what), line \(line)") }
    assertions += 1
}
let vm = AppModel()
func reject(_ edit: StageLanes.Edit, _ why: String) {
    let p = vm.project, count = vm.writes, pauses = vm.pauses
    do { try vm.editStageLane(edit); fatalError("Accepted \(why)") }
    catch { check(vm.project == p && count == vm.writes && pauses == vm.pauses, why) }
}
func rejectedFile(_ file: Project, _ why: String) {
    do { _ = try ProjectFile.decode(JSONEncoder().encode(file)); fatalError("Accepted \(why)") }
    catch { assertions += 1 }
}

var p = Project(name: "Five lanes • light test")
p.fps = 12; p.duration = 2; p.canvasWidth = 360; p.canvasHeight = 144
p.transparentBackground = true
let root = Bone(name: "Wrist", head: Vec2(22,72), length: 21)
var child = Bone(name: "Palm", parentID: root.id, head: Vec2(21,0), length: 15)
child.anim.rotation.setKey(time: 0, value: 20)
p.bones = [root, child]
let art = VectorArt(shapes: [VectorShape(fillHex: "#F07852", commands: Shapes.circle(center: Vec2(43,72), r: 21))])
let dot = Layer(name: "Figure", kind: .vector, art: art, bounds: art.bounds, boundBoneIDs: [child.id], bindingMode: .rigid)
let mark = VectorArt(shapes: [VectorShape(fillHex: "#FECD50", commands: Shapes.circle(center: Vec2(43,20), r: 7))])
let witness = Layer(name: "Light", kind: .vector, art: mark, bounds: mark.bounds)
p.layers = [dot, witness]
let cols: [[UInt8]] = [[38,83,168,255], [223,78,104,255], [107,217,166,255], [255,211,97,255]]
let frames = cols.enumerated().map { i, rgba -> ImageSequence.Frame in
    let px = [UInt8](Array(repeating: rgba, count: 256).joined())
    let png = APNGEncoder.encode(frames:[.init(rgba:px, width:16, height:16, delayNum:1, delayDen:4)])
    return .init(name: "Sample \(i)", pngBase64: png.base64EncodedString(), width: 52, height: 52)
}
let reel = ImageSequence.build(project: &p, frames: frames, fps: 4, hold: 1, name: "Reel")!
let vi = p.layerIndex(reel.id)!
p.layers[vi].anim.x.setKey(time: 0, value: 120)
try PortableMedia.identifyVideo(reel.id, in: &p, fps: 4, hold: 1, stamp: nil)
var geometry = try MeshStage.make(shape: "cube", in: p)
geometry.frames = 4; geometry.spin = 75; geometry.side = 192
let mesh = try geometry.bake(name: "Crystal", in: &p)
let cue = AudioTrack(fileName: "tone.wav", displayName: "Cue", duration: 2)
let source = AudioArrangement.Clip(source: cue, gain: 0.6, pan: 0.5, trimIn: 0.25, length: 1.75, fadeOut: 1.5)
let anchor = AudioArrangement.Clip(source: cue, start: 1.75, gain: 0.2, length: 0.25)
p.audioArrangement = AudioArrangement(clips: [source, anchor])
let legacy = try JSONEncoder().encode(p)
check(!String(decoding: legacy, as: UTF8.self).contains("stageLane"), "legacy has no new fields")
vm.project = try ProjectFile.decode(legacy)
check(vm.project == p, "legacy round-trip")
let oldReel = p.layer(reel.id)!, oldMesh = p.layer(mesh)!
let rig = try vm.editStageLane(.bone(name: "Arm", root: root.id))
let audio = try vm.editStageLane(.audio(name: "Dialogue", clip: 0))
let note = try vm.editStageLane(.note(name: "Supervisor", text: "  Hold for one beat  ", start: 0.75, end: 1.25))
let video = try vm.editStageLane(.video(layer: reel.id))
let model = try vm.editStageLane(.mesh(layer: mesh))
check(model == mesh && video == reel.id, "promote in place")
check(vm.project.layer(note)?.stageLane?.text == "Hold for one beat", "trim note")
check(vm.writes == 5 && vm.pauses == 5, "one transaction per creation")
let ids = Set([rig, audio, note, video, model])
check(ids.isSubset(of: AnimatedLayerIndex(vm.project).listed), "timed layers in filter")
check(ids.isDisjoint(with: vm.project.renderOrder.map(\.id)), "controls not native art")
check(Set(vm.project.layers.compactMap { $0.stageLane?.kind.rawValue }).count == 5, "five distinct kinds")
for id in [rig, audio] { try vm.editStageLane(.range(layer: id, start: 0.5, end: 1.5)) }
for id in [video, mesh] { try vm.editStageLane(.range(layer: id, start: 0.25, end: 1.75)) }
try vm.editStageLane(.playback(layer: video, offset: 0.25, rate: 2, loop: true))
try vm.editStageLane(.playback(layer: mesh, offset: 0, rate: 0.5, loop: true))
try vm.editStageLane(.text(layer: note, text: "NOT-FOR-DELIVERY\n点灯"))
check(vm.project.audioArrangement?.clips[0].fadeOut == 1, "shortening clips also bounds fade")
check(vm.project.layer(mesh)?.meshStage == oldMesh.meshStage, "non-destructive geometry")
check(vm.project.layer(video)?.anim == oldReel.anim, "non-destructive keys")
let withLanes = vm.project
let count = vm.writes
try vm.editStageLane(.muted(layer: audio, muted: false))
check(vm.writes == count, "no-op does not push history")
try vm.editStageLane(.muted(layer: rig, muted: true))
check(!Pose(project: vm.project, time: 1).isVisible(dot), "eye disables rig")
let disabled = vm.project
vm.project = vm.history.undo(current: vm.project, time: 0)!.0
check(withLanes == vm.project, "controller undo")
vm.project = vm.history.redo(current: vm.project, time: 0)!.0
check(disabled == vm.project, "controller redo")
try vm.editStageLane(.muted(layer: rig, muted: false))
check(vm.project == withLanes, "restored")
print("PASS model, legacy, editor transactions, undo/redo and source preservation")

for frame in 0...24 {
    let time = Double(frame) / 12
    let pose = Pose(project: vm.project, time: time)
    let skeleton = (6..<18).contains(frame), shown = (3..<21).contains(frame)
    check(pose.isVisible(dot) == skeleton, "bound child at frame \(frame)")
    check((pose.boneWorld[child.id] != nil) == skeleton, "solver branch \(frame)")
    check(pose.isVisible(witness), "unrelated visible")
    check(StageLanes.notes(in: pose).map(\.id) == ((9..<15).contains(frame) ? [note] : []), "editorial note time")
    let vids = oldReel.childIDs.filter { pose.isVisible(vm.project.layer($0)!) }
    let meshes = oldMesh.childIDs.filter { pose.isVisible(vm.project.layer($0)!) }
    let vIndex = ((frame - 3) * 2 / 3 + 1) % 4, mIndex = ((frame - 3) / 2) % 4
    check(vids == (shown ? [oldReel.childIDs[vIndex]] : []), "video local clock \(frame)")
    check(meshes == (shown ? [oldMesh.childIDs[mIndex]] : []), "mesh local clock \(frame)")
}
var smart = vm.project
smart.smartBones = [SmartBone(name: "Motion", boneID: child.id, inputMin: -20, inputMax: 20,
                            targets: [.init(kind: .layerX, targetID: witness.id, from: 0, to: 13)])]
check(Pose(project: smart, time: 0).layerTransform[witness.id]?.tx == 0, "gated branch does not drive Smart Bone")
check(Pose(project: smart, time: 1).layerTransform[witness.id]?.tx == 13, "active branch drives Smart Bone")
print("PASS 25 full Pose evaluations: time bounds, local clocks, FK, Smart Bone, visibility and non-rendered notes")

reject(.note(name: "arm", text: "oops", start: 0, end: 1), "name collision")
reject(.note(name: "Nil", text: "\u{0000}", start: 0, end: 1), "control character")
reject(.text(layer: note, text: String(repeating: "x", count: 1025)), "long note")
reject(.text(layer: rig, text: "x"), "wrong kind")
reject(.audio(name: "Repeat", clip: 0), "duplicate clip")
reject(.audio(name: "Absent", clip: -1), "negative clip")
reject(.bone(name: "Repeat", root: root.id), "duplicate root")
reject(.bone(name: "Absent", root: UUID()), "missing root")
reject(.range(layer: note, start: 0.5, end: 0.5), "empty span")
reject(.range(layer: rig, start: 0.1, end: 3), "outside project")
reject(.range(layer: audio, start: 0, end: 2), "beyond audio trim")
reject(.range(layer: video, start: .nan, end: 1), "NaN span")
reject(.playback(layer: note, offset: 0, rate: 1, loop: true), "wrong playback target")
reject(.playback(layer: video, offset: 1, rate: 1, loop: false), "past video")
reject(.playback(layer: mesh, offset: 0, rate: 0.05, loop: false), "slow clock")
reject(.playback(layer: mesh, offset: 0, rate: .infinity, loop: true), "non-finite clock")
reject(.mesh(layer: dot.id), "art is not media")
reject(.video(layer: mesh), "wrong media")
reject(.detach(layer: dot.id), "ordinary art")
var corrupt = vm.project
corrupt.layers[vi].stageLane = .video(span: .init(start: 0, end: 1), playback: .init(offset: 0, rate: -1, loop: false))
rejectedFile(corrupt, "negative decoded playback")
corrupt = vm.project; corrupt.layers[vi].stageLane = .audio(clip: source.id)
rejectedFile(corrupt, "audio metadata on switch")
corrupt = vm.project; corrupt.layers[corrupt.layerIndex(audio)!].stageLane = .audio(clip: UUID())
rejectedFile(corrupt, "dangling audio")
corrupt = vm.project; corrupt.layers[corrupt.layerIndex(rig)!].stageLane = .bone(root: UUID(), span: .init(start: 0, end: 1))
rejectedFile(corrupt, "dangling bone")
print("PASS 19 transactional rejections and 4 corrupt-file rejections")

var copy = vm.project
for id in [video, mesh, note, audio, rig] { try StageLanes.apply(.detach(layer: id), in: &copy) }
check(copy.layers == p.layers && copy.assets == p.assets && copy.bones == p.bones, "detach restores original visual sources")
check(copy.audioArrangement == vm.project.audioArrangement, "detach preserves mixer")
copy = vm.project; copy.removeBone(root.id)
check(copy.layer(rig) == nil && copy.layer(dot.id) != nil, "deleting branch removes only control")
try ProjectFile.validate(copy)
copy = vm.project; var reduced = copy.audioArrangement!
reduced.clips.remove(at: 0); StageLanes.installMix(reduced, in: &copy)
check(copy.layer(audio) == nil && copy.audioArrangement?.clips.first == anchor, "delete clip not rebound")
try ProjectFile.validate(copy)
copy = vm.project
let pasted = Clipboard.paste(Clipboard.copyLayer(rig, from: copy, includeBones: true), into: &copy)
check(pasted.count == 1 && copy.layer(pasted[0])?.stageLane?.root != root.id, "remap copied controller")
try ProjectFile.validate(copy)
let dropped = Clipboard.paste(Clipboard.copyLayer(audio, from: copy, includeBones: true), into: &copy)
check(dropped.isEmpty, "visual clipboard never grants audio")
var host = Project(name: "Host")
let link = try LinkedScenes.attach(source: vm.project, sourceID: "source", hostID: "host", to: &host)
let local = host.linkedSceneList.first!
check(local.layers[audio] == nil && host.audioArrangement == nil, "visual link excludes mixer")
check(host.layer(local.layers[rig])?.stageLane?.root == local.bones[root.id], "remap linked skeleton")
check(!Pose(project: host, time: 0).isVisible(host.layer(local.layers[dot.id])!), "linked gate works")
try LinkedScenes.refresh(link, source: vm.project, hostID: "host", in: &host)
try ProjectFile.validate(host)
let snapshot = host
do { try StageLanes.apply(.detach(layer: local.layers[rig]!), in: &host); fatalError("edited a linked layer") }
catch { check(snapshot == host, "read-only linked lane") }
print("PASS detach, deletions, UUID remap, visual link, refresh and read-only protection")

let tone: [Float] = (0..<96_000).map { Float(0.7 * sin(Double($0) * 2 * Double.pi * 440 / 48_000)) }
let file = out.appendingPathComponent(cue.fileName)
try VoiceSamples.writeWAV(file, samples: tone, sampleRate: 48_000)
let samples = VoiceSamples.readWAV(file, sampleRate: 48_000)!
let reader: AudioMixEngine.Reader = { track, range, consume in
    check(track.fileName == cue.fileName && range.upperBound <= samples.count, "reader selected source")
    let block = samples[range].flatMap { [$0, $0] }
    try consume(block)
}
vm.project.audioArrangement?.clips.reverse()
try vm.editStageLane(.muted(layer: audio, muted: true))
check(vm.project.audioArrangement?.clips[1].muted == true && vm.project.audioArrangement?.clips[0].muted == false,
      "persistent stem UUID after reorder")
let quiet = try AudioMixEngine.render(vm.project.audioArrangement!, duration: 2, read: reader)
check(quiet.samples[48_000..<144_000].allSatisfy { $0 == 0 }, "muted lane zero across all samples")
check(quiet.samples[168_000...].contains { $0 != 0 }, "witness survives mute")
try vm.editStageLane(.muted(layer: audio, muted: false))
let mix = vm.project.audioArrangement!
let result = try AudioMixEngine.render(mix, duration: 2, read: reader)
check(result.samples[..<48_000].allSatisfy { $0 == 0 }, "no audio preroll")
check(result.samples[48_000..<144_000].contains { abs($0) > 0.25 }, "audible lane")
check(result.samples[144_000..<168_000].allSatisfy { $0 == 0 }, "no audio postroll")
check(abs(result.samples[48_101] - 2 * result.samples[48_100]) < 0.0001, "preserve stereo pan")
let printed = out.appendingPathComponent("mix.wav")
try result.write(to: printed)
let master = AudioTrack(fileName: printed.lastPathComponent, displayName: "Mix", duration: 2)
try AudioMixEngine.publish(master, mix: mix, to: &vm.project)
check(vm.project.audioArrangement?.isPublished(in: vm.project) == true, "master applied")
let pack = out.appendingPathComponent("Five-Lanes.animuse-pack")
try ProjectPack.save(vm.project, audioURL: printed, to: pack)
let loaded = try ProjectPack.loadSources(Data(contentsOf: pack))
check(loaded.project == vm.project && loaded.sources[cue.fileName] != nil, "editable pack round-trip")
let html = HTMExport.encode(project: loaded.project, audio: loaded.audio, audioMime: "audio/wav", options: .init(fps: 12))
check(html.contains("data:audio/wav;base64,") && !html.contains("NOT-FOR-DELIVERY"), "master embedded, editorial note not burned in")
try html.write(to: out.appendingPathComponent("Five-Lanes.html"), atomically: true, encoding: .utf8)
try vm.editStageLane(.muted(layer: audio, muted: true))
check(vm.project.audioArrangement?.needsRender == true && vm.project.audio == master, "no silent replacement of published audio")
print("PASS real 48 kHz stereo mix, editable source pack, HTML runtime and unpublished-change guard")
print("PASS StageLanes: \(assertions) assertions.")

