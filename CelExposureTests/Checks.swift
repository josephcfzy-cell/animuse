import Foundation

var assertions = 0
func expect(_ ok: @autoclosure () -> Bool, _ why: String) {
    assertions += 1
    precondition(ok(), why)
}
func failure(_ f: () throws -> Void) {
    do { try f(); preconditionFailure("Expected rejection") } catch {}
    assertions += 1
}
let stroke = VectorShape(fillHex: "#ffa455", commands: Shapes.circle(center: Vec2(42, 38), r: 22))

@MainActor func verifyCels() throws {
    // The production UI command entry can be isolated from UIKit and AVFoundation
    // while preserving Project, poses and history semantics.
    let model = AppModel()
    model.project.fps = 120
    model.project.duration = 1
    model.createCelTrack("曝光测试")
    guard let root = model.selectedCelTrack else { preconditionFailure("No selected track") }
    expect(model.tool == .draw && model.history.canUndo, "new track is one editor operation")
    var p = model.project
    let blank = CelExposure.active(rootID: root, at: 0, in: p)!
    expect(blank.art == nil, "blank cel contains no art")
    let oneFrame = 1.0 / 120.0

    // Adjacent 120 Hz keys exercise the actual hold timeline, not rounded seconds.
    model.scrub(to: oneFrame)
    model.drawInCel(stroke, root: root)
    p = model.project
    let firstArt = CelExposure.active(rootID: root, at: oneFrame, in: p)!
    expect(firstArt.id != blank.id && firstArt.art?.shapes.count == 1, "first stroke inside hold creates independent art")
    model.drawInCel(stroke, root: root)
    p = model.project
    expect(CelExposure.active(rootID: root, at: oneFrame, in: p)?.art?.shapes.count == 2, "second stroke edits active drawing")
    try CelExposure.stamp(rootID: root, at: 2 * oneFrame, mode: .duplicate, in: &p)
    let copy = CelExposure.active(rootID: root, at: 2 * oneFrame, in: p)!
    expect(copy.id != firstArt.id && copy.art == p.layer(firstArt.id)?.art, "copy preserves drawing without sharing ID")
    let reused = try CelExposure.stamp(rootID: root, at: 3 * oneFrame, mode: .reuse, in: &p)
    expect(reused == copy.id, "reuse intentionally shares artwork")
    try CelExposure.append(stroke, rootID: root, at: 3 * oneFrame, in: &p)
    expect(CelExposure.active(rootID: root, at: 2 * oneFrame, in: p)?.art?.shapes.count == 3, "earlier reused instance reflects edit")
    expect(p.layer(firstArt.id)?.art?.shapes.count == 2, "old independent art untouched")
    let before = p
    let initial = TimelineKey(row: .switchLayer(root), keyID: p.layer(root)!.anim.switchIndex.keys.first!.id)
    let second = TimelineKey(row: .switchLayer(root), keyID: p.layer(root)!.anim.switchIndex.keys[1].id)
    expect(TimelineEditing.move([initial], by: oneFrame, in: &p) == .protectedKey, "generic timeline protects zero exposure")
    expect(TimelineEditing.move([second], by: oneFrame / 2, in: &p) == .protectedKey, "generic timeline protects integer cel grid")
    failure { try CelExposure.moveKey(rootID: root, from: 2 * oneFrame, to: 3 * oneFrame, in: &p) }
    failure { try CelExposure.eraseKey(rootID: root, at: 0, in: &p) }
    failure { try CelExposure.stamp(rootID: root, at: p.duration, mode: .blank, in: &p) }
    expect(p == before, "refusals must not change the scene")
    try CelExposure.moveKey(rootID: root, from: 3 * oneFrame, to: 7 * oneFrame, in: &p)
    try CelExposure.eraseKey(rootID: root, at: 2 * oneFrame, in: &p)
    expect(CelExposure.active(rootID: root, at: 4 * oneFrame, in: p)?.id == firstArt.id &&
           CelExposure.active(rootID: root, at: 7 * oneFrame, in: p)?.id == copy.id, "move/erase exposure without deleting owned drawings")
    // At each real output frame exactly one drawing on this track is evaluated.
    for k in 0..<120 {
        let t = Double(k) / 120
        let pose = Pose(project: p, time: t)
        for layer in [blank,firstArt,copy] {
            expect(pose.isVisible(p.layer(layer.id)!) == (CelExposure.active(rootID: root, at: t, in: p)?.id == layer.id),
                   "editor pose follows actual authored exposures")
        }
    }
    // Group position is respected when drawing in world coordinates.
    let ri = p.layerIndex(root)!
    p.layers[ri].anim.x.keys = [Keyframe(time: 0, value: 31)]
    let d = try CelExposure.append(stroke, rootID: root, at: 30 * oneFrame, in: &p)
    let pos = p.layer(d)!.art!.shapes[0].commands[0]
    if case .move(let v) = pos {
        expect(abs(v.x - 11) < 1e-7, "convert world-pointer coordinates using drawing's evaluated parent transform")
    } else { preconditionFailure("Expected path move") }
    // Ground imported art into a genuinely editable cel, preserving old layer.
    let sourceArt = VectorArt(shapes: [stroke])
    let source = Layer(name: "Imported vector", kind: .vector, art: sourceArt, bounds: sourceArt.bounds)
    p.layers.append(source)
    let captured = try CelExposure.capture(vectorID: source.id, rootID: root, at: 40 * oneFrame, in: &p)
    expect(p.layer(source.id) == source && p.layer(captured)?.art?.shapes.count == 1, "vector transfer leaves original art intact")
    let frozen = p
    failure { try CelExposure.capture(vectorID: source.id, rootID: root, at: 40 * oneFrame, in: &p) }
    expect(p == frozen, "capture cannot clobber nonempty art by default")
    var overlaid = p
    var exposureOverride = LayerAnimation()
    exposureOverride.switchIndex = Track(defaultValue: 0, isDiscrete: true, keys: [Keyframe(time: 0, value: 0)])
    let linked = ActionClip(name: "覆写显示", duration: 1, bones: [:], layers: [root: exposureOverride])
    try overlaid.storeAction(linked)
    try overlaid.linkAction(clipID: linked.id, name: "显示空格", start: 0, duration: 1)
    let withoutEdit = overlaid
    failure { try CelExposure.append(stroke, rootID: root, at: 40 * oneFrame, in: &overlaid) }
    expect(overlaid == withoutEdit, "do not edit hidden drawing under a linked action")
    let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let url = out.appendingPathComponent("CelStudy.animuse-pack")
    try ProjectPack.save(p, audioURL: nil, to: url)
    let loaded = try ProjectPack.load(Data(contentsOf: url)).0
    expect(loaded == p, "packed scene round trip preserves keys and whole vector cels")
    // The player frame index below is read as f/60 s, so the page must play at 60 fps.
    let html = HTMExport.encode(project: loaded, audio: nil, options: .init(fps: 60, loops: false))
    try html.write(to: out.appendingPathComponent("CelStudy.html"), atomically: true, encoding: .utf8)
    let rootIndices = loaded.renderOrder.indices.filter { loaded.renderOrder[$0].tags.contains(CelExposure.drawingTag) }
    let frames = [0, 1, 2, 4, 15, 20]
    let expected = frames.map { f in
        let pose = Pose(project: loaded, time: Double(f) / 60)
        return rootIndices.filter { pose.isVisible(loaded.renderOrder[$0]) }.map { "L" + String($0) }
    }
    try JSONEncoder().encode(expected).write(to: out.appendingPathComponent("cel-frames.json"))
}

try MainActor.assumeIsolated {
    try verifyCels()
}
print("PASS cels: \(assertions) entry, 120 Hz, retained art, transform, visibility and pack assertions")
