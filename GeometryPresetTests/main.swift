import Foundation
var checks = 0
func check(_ pass: Bool, _ label: String) {
    if !pass { print("FAIL", label); exit(1) }; checks += 1
}
func reject(_ label: String, _ body: () throws -> Void) {
    do { try body(); check(false, label) } catch { check(true, label) }
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let app = AppModel()
app.project.name = "色板与形状练习"
app.project.duration = 2
app.project.fps = 24
app.project.canvasWidth = 768
app.project.canvasHeight = 360
app.project.backgroundHex = "#151C27"
app.project.transparentBackground = false
let before = app.project
let colors = ["#FFAE6B", "#72C7C8", "#ED7696", "#9BA7FF", "#FCD579", "#74DBAC", "#FF9CC9"]
let positions = [Vec2(108,100),Vec2(292,100),Vec2(476,100),Vec2(660,100),
                 Vec2(174,262),Vec2(384,262),Vec2(594,262)]
var testShapes: [GeometryPreset.Spec] = []
for (i, kind) in GeometryPreset.Kind.allCases.enumerated() {
    let spec = GeometryPreset.Spec(kind:kind, center:positions[i], width:128, height:100,
        fillHex:colors[i], strokeHex:kind == .spiral ? colors[i] : "#F0E5DE88", strokeWidth:kind == .spiral ? 5 : 2,
        count:kind == .spiral ? 3 : 6)
    testShapes.append(spec)
    let art = try GeometryPreset.art(spec)
    let id = try app.insertGeometry(spec, epoch:app.documentEpoch, revision:app.revision)
    guard let layer = app.project.layer(id), let shape = layer.art?.shapes.first else { fatalError() }
    check(layer.name == kind.title && app.selectedLayer == id && layer.kind == .vector, "native editor selects \(kind)")
    check(layer.art == art && layer.bounds == art.bounds && layer.pivot == positions[i], "preview and actual created geometry")
    check(abs(art.bounds.width - spec.width - spec.strokeWidth - 2) < 0.000001, "x design extent")
    check(abs(art.bounds.height - spec.height - spec.strokeWidth - 2) < 0.000001, "y design extent")
    let points = PointEditing.points(in:art).filter { $0.ref.role == .anchor }
    check(points.count > 2, "actual editable points")
    if kind == .spiral {
        check(shape.commands.count == 25 && shape.commands.last != .close && shape.fillHex == "#00000000", "unfilled cubic spiral")
    } else {
        check(shape.commands.last == .close && shape.fillHex == colors[i], "closed filled shape")
    }
}
check(app.history.undoStack.count == 7, "one undo event per insert")
let all = app.project
let undo = app.history.undo(current: all, time:0)
check(undo?.0.layers.count == 6, "undo last shape only")
if let prev = undo?.0 { check(app.history.redo(current:prev,time:0)?.0 == all, "redo restores exact source") }
reject("invalid editor revision") { try app.insertGeometry(testShapes[0], epoch:app.documentEpoch, revision:0) }
reject("invalid editor document") { try app.insertGeometry(testShapes[0], epoch:UUID(), revision:app.revision) }
var wrong = testShapes[0]
wrong.width = .nan
reject("non-finite dimensions") { try app.insertGeometry(wrong, epoch:app.documentEpoch, revision:app.revision) }
wrong = testShapes[0]; wrong.fillHex = "#FFFFFF00"; wrong.strokeHex = nil
reject("fully invisible geometry") { try app.insertGeometry(wrong, epoch:app.documentEpoch, revision:app.revision) }
wrong = testShapes[0]; wrong.fillHex = "#掉颜色"
reject("bad color") { try app.insertGeometry(wrong, epoch:app.documentEpoch, revision:app.revision) }
wrong = testShapes[0]; wrong.name = "new\nline"
reject("control characters") { try app.insertGeometry(wrong, epoch:app.documentEpoch, revision:app.revision) }
wrong = testShapes[4]; wrong.count = 300
reject("unbounded tips") { try app.insertGeometry(wrong, epoch:app.documentEpoch, revision:app.revision) }
wrong = testShapes[4]; wrong.detail = .infinity
reject("invalid inner radius") { try app.insertGeometry(wrong, epoch:app.documentEpoch, revision:app.revision) }
wrong = testShapes[6]; wrong.strokeWidth = 0
reject("open spiral needs a visible stroke") { try app.insertGeometry(wrong, epoch:app.documentEpoch, revision:app.revision) }
check(app.project == all && app.revision == 7, "all failed write attempts leave live project unchanged")
var absurd = all
absurd.layers[0].order = Int.max
reject("order addition overflow fails") { try GeometryPreset.insert(testShapes[0],into:&absurd) }
check(absurd.layers.count == 7, "overflow no insertion")

let plain = output.appendingPathComponent("Shapes-Workshop.animuse-pack")
try ProjectPack.save(all, audioURL:nil, to:plain)
let reopened = try ProjectPack.load(Data(contentsOf:plain)).0
check(reopened == all, "exact pack exchange of all produced geometry")
let fresh = try ProjectFile.decode(JSONEncoder().encode(before))
check(fresh == before, "old projects do not require new fields")
var changed = reopened
var art = changed.layers[0].art!
let point = PointEditing.points(in:art).first { $0.ref.role == .anchor }!
PointEditing.move(point.ref,in:&art,to:point.position + Vec2(32,22),moveHandles:true)
changed.layers[0].art = art
changed.layers[0].bounds = art.bounds
let frame = try StandaloneSVG.encode(reopened,time:0)
let after = try StandaloneSVG.encode(changed,time:0)
check(frame != after, "original anchor moves actual render shape")
try frame.write(to: output.appendingPathComponent("Shapes-Workshop.svg"))
try after.write(to: output.appendingPathComponent("Shapes-Moved-Anchor.svg"))
try HTMExport.encode(project:reopened,audio:nil).write(to:output.appendingPathComponent("Shapes-Workshop.html"),atomically:true,encoding:.utf8)
print("PASS GeometryPreset \(checks) assertions; seven editable shapes, preview parity, undo/redraw, invalid attempts, reopened project and real SVG")
