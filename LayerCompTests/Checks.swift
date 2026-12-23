import Foundation

private var total = 0
private func check(_ ok: @autoclosure () -> Bool, _ detail: String, line: Int = #line) {
    guard ok() else { fatalError("LayerComp failure at \(line): \(detail)") }
    total += 1
}
private func rejects(_ detail: String, _ body: () throws -> Void) {
    do { try body(); fatalError("Unexpected success: \(detail)") }
    catch { total += 1 }
}

private func sample() -> Project {
    var p = Project(name: "海港")
    var group = Layer(name: "角色", kind: .group, visible: false)
    var turns = Layer(name: "角度", kind: .switchLayer, parentID: group.id)
    var side = Layer(name: "侧面", kind: .vector, parentID: turns.id)
    let front = Layer(name: "正面", kind: .vector, parentID: turns.id)
    let extra = Layer(name: "隐藏草图", kind: .vector, parentID: group.id, visible: false)
    let bg = Layer(name: "环境", kind: .vector)
    let mask = Layer(name: "遮罩", kind: .vector, visible: false)
    let bone = Bone(name: "控制器")
    turns.childIDs = [side.id, front.id]
    group.childIDs = [turns.id, extra.id]
    turns.anim.switchIndex.setKey(time: 0, value: 0)
    turns.anim.switchIndex.setKey(time: 1, value: 1)
    side.anim.opacity.setKey(time: 0, value: 0.75)
    side.anim.x.setKey(time: 1, value: 120)
    side.maskLayerID = mask.id
    side.boundBoneIDs = [bone.id]
    p.layers = [group, turns, side, front, extra, bg, mask]
    p.bones = [bone]
    p.camera.zoom.setKey(time: 0.5, value: 1.3)
    p.markers = [Marker(time: 1.0, name: "转身")]
    p.audio = AudioTrack(fileName: "镜头.wav", displayName: "对白", duration: 4.0)
    return p
}

@main enum Tests {
    @MainActor static func main() async throws {
        let p = sample()
        let vm = AppModel()
        vm.documentName = p.name; vm.project = p; vm.currentTime = 1
        let group = p.layers[0], side = p.layers[2], front = p.layers[3], bg = p.layers[5]
        let legacy = try JSONEncoder().encode(p)
        check(!String(decoding: legacy, as: UTF8.self).contains("layerComp"), "old files omit optional metadata")
        let old = try ProjectFile.decode(legacy)
        check(old == p && old.layerCompList.isEmpty && !old.canRestoreLayerComp, "old project roundtrip")
        try vm.editLayerComp(.capture("  原始  ", []))
        try vm.editLayerComp(.capture("演员", [group.id]))
        try vm.editLayerComp(.capture("环境", [bg.id]))
        let presets = vm.project.layerCompList
        let beauty = presets[0], cast = presets[1], clean = presets[2]
        check(beauty.name == "原始" && beauty.visibility.count == 7, "trim/capture all eyes")
        check(vm.project.layers == p.layers && vm.project.layerCompRestore == nil, "saving is not applying")
        check(vm.history.undoStack.count == 3 && vm.revision == 3, "one undo per command")
        check(cast.visibility[group.id] == true && cast.visibility[bg.id] == false, "isolate group")
        check(cast.visibility[side.id] == true && cast.visibility[front.id] == true, "capture eyes, not active switch")
        check(cast.visibility[p.layers[4].id] == false && cast.visibility[p.layers[6].id] == false, "draft and stencil remain hidden")
        let authored = vm.project
        rejects("duplicate") { try vm.editLayerComp(.capture(" 原始 ", [group.id])) }
        rejects("empty") { try vm.editLayerComp(.capture("\n ", [])) }
        rejects("invalid input") { try vm.editLayerComp(.capture("无", [UUID()])) }
        rejects("invalid rename") { try vm.editLayerComp(.rename(cast.id, "A\nB")) }
        rejects("missing") { try vm.editLayerComp(.apply(UUID())) }
        rejects("nothing to restore") { try vm.editLayerComp(.restore) }
        check(vm.project == authored && vm.revision == 3, "failures leave undo and project untouched")
        try vm.editLayerComp(.apply(cast.id))
        let displayed = vm.project
        check(displayed.canRestoreLayerComp && vm.history.undoStack.count == 4, "first apply creates return")
        check(displayed.camera == p.camera && displayed.audio == p.audio && displayed.markers == p.markers &&
              displayed.bones == p.bones && displayed.layers.map(\.anim) == p.layers.map(\.anim), "only eyes, no channels")
        check(displayed.layer(side.id)?.maskLayerID == p.layers[6].id, "external matte remains wired")
        let a = Pose(project: displayed, time: 0), b = Pose(project: displayed, time: 1.5)
        check(a.effectiveOpacity(side) == 0.75 && !a.isVisible(front), "switch A and keyed opacity")
        check(b.isVisible(front) && !b.isVisible(side) && !b.isVisible(bg), "switch B on schedule")
        check(PSDLayerVisibility.isVisible(side, in: a) && !PSDLayerVisibility.isVisible(side, in: b), "PSD switch matching")
        try vm.editLayerComp(.apply(cast.id))
        check(vm.revision == 4 && vm.history.undoStack.count == 4, "identical re-apply is a no-op")
        vm.undo()
        check(vm.project == authored && vm.currentTime == 1, "real AppModel undo")
        rejects("redo not consumed") { try vm.editLayerComp(.remove(UUID())) }
        vm.redo()
        check(vm.project == displayed, "real AppModel redo")
        try vm.editLayerComp(.apply(clean.id))
        let another = vm.project
        check(another.layer(group.id)?.visible == false && another.layer(bg.id)?.visible == true, "second pass")
        // Fixed file names in the shared temp directory would collide with a previous run's
        // archives, which the writer rightly refuses to overwrite.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("animuse-comps." + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let library = DocumentLibrary(directory: tmp.appendingPathComponent("Shelf"))
        let file = DocumentLibrary.draft(name: p.name)
        try library.save(another, to: file)
        vm.project = try library.open(id: file.id).0
        check(vm.project == another && vm.project.canRestoreLayerComp, "on-disk reopen with return")
        let pack = tmp.appendingPathComponent("comp.animuse-pack")
        try ProjectPack.save(vm.project, audioURL: nil, to: pack)
        let unpacked = try ProjectPack.load(Data(contentsOf: pack)).0
        check(unpacked == another, "full package reopen")
        try vm.editLayerComp(.restore)
        check(vm.project == authored, "restore to before first apply across file restart")
        try vm.editLayerComp(.rename(clean.id, "Matte/../../背景"))
        rejects("case insensitive") { try vm.editLayerComp(.capture("matte/../../背景", [])) }
        try vm.editLayerComp(.apply(cast.id))
        try vm.editLayerComp(.update(beauty.id))
        check(vm.project.layerCompList[0].visibility == cast.visibility, "explicit update replaces eyes")
        try vm.editLayerComp(.remove(beauty.id))
        try vm.editLayerComp(.remove(cast.id))
        try vm.editLayerComp(.remove(clean.id))
        check(vm.project.layerComps == nil && vm.project.canRestoreLayerComp, "deleting presets preserves return")
        try vm.editLayerComp(.restore)
        check(vm.project == p, "all metadata removed and original shot restored")
        var current = authored
        current.layers.reverse()
        current.layers[current.layerIndex(side.id)!].name = "改名"
        current.removeLayer(front.id)
        let new = Layer(name: front.name, kind: .vector, visible: false)
        current.layers.append(new)
        let before = current
        try current.applyLayerComp(id: cast.id)
        check(current.layer(new.id)?.visible == false && current.layer(side.id)?.visible == true, "UUID not name; new layer ignored")
        current.layers[current.layerIndex(new.id)!].visible = true
        try current.restoreLayerComp()
        check(current.layer(new.id)?.visible == true, "new layer not silently reset")
        check(current.layers.dropLast() == before.layers.dropLast(), "old members roundtrip after reorder")
        var solo = p
        let singles = try solo.addLayerComp(name: "两个对象", isolating: [side.id, bg.id])
        try solo.applyLayerComp(id: singles)
        check(solo.layers[0].visible && solo.layers[1].visible && solo.layers[2].visible &&
              !solo.layers[3].visible && solo.layers[5].visible, "ancestors and multiple selections")
        try solo.commitLayerComp()
        check(!solo.canRestoreLayerComp && solo.layers[0].visible, "commit adopts current eyes")
        var broken = authored
        broken.layerComps?.append(cast)
        rejects("duplicate IDs") { try ProjectFile.validate(broken) }
        broken = authored; broken.layerComps?[0].visibility = [:]
        rejects("empty visibility") { try ProjectFile.validate(broken) }
        broken = authored; broken.layers = [new]
        let initial = broken
        rejects("all stale") { try broken.applyLayerComp(id: cast.id) }
        check(broken == initial, "fully stale preset rolls back")
        var cycle = p; cycle.layers[0].parentID = side.id
        rejects("parent cycle") { try cycle.addLayerComp(name: "环", isolating: [side.id]) }
        var limit = p
        for i in 1...64 { try limit.addLayerComp(name: "组合 \(i)") }
        rejects("budget") { try limit.addLayerComp(name: "第六十五个") }

        // A linked source may refresh while the user is previewing. The
        // displayed eyes must not become permanent local override channels.
        var source = Project(name: "母版")
        let s = Layer(name: "演员", kind: .vector)
        let t = Layer(name: "道具", kind: .vector, visible: false)
        source.layers = [s, t]
        var host = Project(name: "镜头")
        host.layers = [bg]
        let link = try LinkedScenes.attach(source: source, sourceID: "master", hostID: "shot", to: &host)
        let map = host.linkedSceneList[0].layers
        let castID = map[s.id]!, propID = map[t.id]!
        let matte = try host.addLayerComp(name: "单独背景", isolating: [bg.id])
        let beforePreview = host
        try host.applyLayerComp(id: matte)
        check(host.linkedScenes == beforePreview.linkedScenes, "no rewrite of link metadata")
        source.layers[1].visible = true
        try LinkedScenes.refresh(link, source: source, hostID: "shot", in: &host)
        check(host.layer(propID)?.visible == false, "refresh preserves active preview")
        try host.restoreLayerComp()
        check(host.layer(propID)?.visible == true && host.layer(castID)?.visible == true, "restore sees refreshed source")
        host.layers[host.layerIndex(castID)!].visible = false
        try host.applyLayerComp(id: matte)
        try LinkedScenes.refresh(link, source: source, hostID: "shot", in: &host)
        try host.restoreLayerComp()
        check(host.layer(castID)?.visible == false, "real pre-existing local override survives refresh")
        try host.applyLayerComp(id: matte)
        source.layers.removeLast()
        try LinkedScenes.refresh(link, source: source, hostID: "shot", in: &host)
        check(host.layer(propID) == nil && host.canRestoreLayerComp, "temporary eye does not block deletion")
        try host.restoreLayerComp()
        check(host.layer(propID) == nil && host.layer(castID)?.visible == false, "no resurrection")

        // Comp export on the live AppModel entry point. The sink only receives
        // the immutable worker arguments; no simulated movie is ever written.
        vm.project = displayed
        try vm.editLayerComp(.rename(clean.id, "Matte/../../背景"))
        let live = vm.project, revisions = vm.revision, history = vm.history.undoStack.count
        var options = ExportOptions()
        options.format = .pngSequence
        vm.startExport(options: options, layerCompID: clean.id)
        await vm.exportTask?.value
        let received = Exporter.received!
        check(received.layer(bg.id)?.visible == true && received.layer(group.id)?.visible == false, "worker receives chosen pass")
        check(Exporter.settings?.outputStem("Animuse-frames") == "Animuse-frames-Matte背景", "safe pass suffix")
        check(received.audio == live.audio && received.camera == live.camera && received.duration == live.duration, "export preserves non-eye channels")
        check(vm.project == live && vm.revision == revisions && vm.history.undoStack.count == history, "no dirtying live preview on export")
        Exporter.received = nil
        vm.startExport(options: options, layerCompID: UUID())
        check(vm.exportTask == nil && Exporter.received == nil && vm.project == live, "missing pass does not export wrong scene")
        options.format = .psd
        vm.startExport(options: options, layerCompID: clean.id)
        check(vm.exportTask == nil && Exporter.received == nil, "do not mislabel layered files as isolated")
        vm.startExport(options: options)
        await vm.exportTask?.value
        check(Exporter.received == live && Exporter.settings?.outputStem() == "Animuse", "default export unchanged")
        options.format = .pngSequence
        options.splitLayerComps = true
        Exporter.received = nil
        vm.startExport(options: options, layerCompID: cast.id)
        check(vm.exportTask == nil && Exporter.received == nil, "cannot mix all and single pass modes")
        vm.startExport(options: options)
        await vm.exportTask?.value
        check(Exporter.settings?.splitLayerComps == true && Exporter.received == live, "unmodified source to split worker")

        // Write a real UTF-8 ZIP and verify every PNG entry and CRC. Fixed
        // one-pixel inputs exercise the writer, not Apple's graphics stack.
        let dark = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let clear = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=")!
        let bundle = tmp.appendingPathComponent("passes.zip")
        var passes = live
        passes.fps = 2
        passes.transparentBackground = false
        try passes.renameLayerComp(id: beauty.id, name: "Matte背景")
        let kept = passes
        var prepared = 0, stamps = [Double](), notices = [Double]()
        let written = try LayerCompArchive.write(project: passes, frames: 3, to: bundle, prepare: { pass in
            prepared += 1
            check(pass.transparentBackground && pass.backgroundGradient == nil, "transparent output")
        }, png: { pass, time in
            stamps.append(time)
            return Pose(project: pass, time: time).isVisible(side) ? dark : clear
        }, progress: { notices.append($0) })
        let entries = try ZipReader.read(Data(contentsOf: bundle))
        check(written == 9 && entries.count == 9 && prepared == 3, "three passes, three frames")
        check(stamps == [0,0.5,1,0,0.5,1,0,0.5,1] && notices == (1...9).map { Double($0) / 9 }, "pass times and progress")
        check(entries[0].name == "01-Matte背景/frame_00000.png" && entries[8].name == "03-Matte背景/frame_00002.png",
              "sanitize untrusted names and disambiguate collisions")
        check(entries.map(\.data) == [clear,clear,clear,dark,dark,clear,clear,clear,clear], "ordered payloads follow real pose")
        check(passes == kept, "split leaves project untouched")
        rejects("existing files are not overwritten") {
            _ = try LayerCompArchive.write(project: passes, frames: 1, to: bundle, prepare: { _ in },
                                           png: { _, _ in clear }, progress: { _ in })
        }
        let partial = tmp.appendingPathComponent("partial.zip")
        rejects("cancellation aborts staging") {
            _ = try LayerCompArchive.write(project: passes, frames: 2, to: partial, prepare: { _ in },
                png: { _, t in if t > 0 { throw CancellationError() }; return clear }, progress: { _ in })
        }
        rejects("zip entry budget before work") {
            _ = try LayerCompArchive.write(project: passes, frames: Int.max, to: partial, prepare: { _ in fatalError("unexpected render") },
                png: { _, _ in clear }, progress: { _ in })
        }
        var stale = passes
        stale.layerComps?[2].visibility = [UUID(): true]
        rejects("preflight catches stale final pass before first render") {
            _ = try LayerCompArchive.write(project: stale, frames: 1, to: partial, prepare: { _ in fatalError("unexpected render") },
                png: { _, _ in clear }, progress: { _ in })
        }
        let listing = try FileManager.default.contentsOfDirectory(atPath: tmp.path)
        check(!listing.contains("partial.zip") && !listing.contains(where: { $0.hasPrefix(".animuse-comps-") }), "no partial output")
        print("PASS LayerComp: \(total) assertions, editor undo/redo, local shelf/pack reopen, switches/masks, linked refresh and immutable export dispatch (recording sink), real 3-pass ZIP using PNG fixtures.")
    }
}
