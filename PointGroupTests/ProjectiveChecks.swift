var checks = 0
func verify(_ ok:Bool,_ reason:String) {
    precondition(ok,reason); checks += 1
}
func refuse(_ original:Project,_ op:PointGroupEdit.Operation,ids:[Int]=[],keyed:Bool=true) {
    let vm = AppModel(); vm.project = original
    do {
        try vm.editPointGroup(layerID:original.layers[0].id,shape:0,anchors:ids,op:op,time:1,keyed:keyed)
        fatalError("unexpectedly accepted edit")
    } catch {
        verify(vm.project == original && !vm.history.canUndo && !vm.paused,"atomic refusal")
    }
}
let out = URL(fileURLWithPath:CommandLine.arguments[1])
let p = try ProjectiveFixture.source(), original = p.layers[0], initial = original.art!
let groups = try PointGroupEdit.marquee(initial,shape:0,from:Vec2(440,220),to:Vec2(20,20))
verify(groups == [0,1,2],"reversed marquee")
do { _ = try PointGroupEdit.marquee(initial,shape:0,from:Vec2(100,60),to:Vec2(105,85)); fatalError("empty marquee") } catch { checks += 1 }
let vm = AppModel(); vm.project = p
vm.selectedPoint = PointRef(shape:0,command:2,role:.anchor)
let dest = ProjectiveFixture.corners
let op = PointGroupEdit.Operation.perspective(corners:dest)
let changed = try vm.editPointGroup(layerID:original.id,shape:0,anchors:groups,op:op,time:1,keyed:true)
let next = vm.project.layers[0], keys = next.pointAnimation!.keys
verify(changed == 3 && vm.paused && vm.changes == 1 && vm.history.undoStack.count == 1 && vm.selectedPoint == nil,"controller commit")
verify(next.art!.shapes[0].commands.count > 8 && next.art!.shapes[0].commands.count < 154,"adaptive split")
verify(next.art!.shapes[0].hiddenAnchors == [next.art!.shapes[0].commands.count-2],"source point index")
verify(keys.map(\.id) == original.pointAnimation!.keys.map(\.id) && keys.map(\.time) == [0,1,1.75],"key ID/time")
verify(keys[1].hold && keys[1].curveWindow == Vec2(0.1,0.9) && keys[1].easing == .easeInOut,"hold/window")
verify(next.pivot == original.pivot && next.bounds == original.bounds,"pivot/setup bounds")
verify(next.art!.shapes[1] == initial.shapes[1],"unrelated shape")
verify(vm.history.undo(current:vm.project,time:0)?.0 == p && vm.history.redo(current:p,time:0)?.0 == vm.project,"undo/redo")
let local = try ProjectiveFixture.source(keyed:false)
var unkeyed = local
try PointGroupEdit.apply(layerID:local.layers[0].id,shape:0,anchors:[],operation:op,time:0,keyed:false,in:&unkeyed)
verify(unkeyed.layers[0].art!.shapes == next.vectorArt(at:1)!.shapes && !unkeyed.layers[0].hasPointKeys,"static and keyed current shapes")
var part = local
try PointGroupEdit.apply(layerID:local.layers[0].id,shape:0,anchors:[0,1],operation:op,time:0,keyed:false,in:&part)
let untouched = part.layers[0].art!.shapes[0].commands.dropLast().last!
verify(untouched == local.layers[0].art!.shapes[0].commands[2],"boundary quadratic end owns its handle")
var pivot = local
try PointGroupEdit.apply(layerID:local.layers[0].id,shape:0,anchors:[0],
    operation:.affine(scale:Vec2(1.5,1),rotation:90,shear:Vec2(0.25,0),offset:Vec2(4,8),pivot:Vec2(32,16)),time:0,keyed:false,in:&pivot)
verify(pivot.layers[0].art!.shapes[0].commands[0].endPoint!.distance(to:Vec2(20,28)) < 1e-8,"custom pivot/order")
refuse(p,.perspective(corners:[dest[0],dest[2],dest[1],dest[3]]))
refuse(p,.perspective(corners:[dest[0],dest[1],dest[2],dest[2]]))
refuse(p,.perspective(corners:[Vec2(.nan,0),dest[1],dest[2],dest[3]]))
refuse(p,op,ids:[0,0,1]); refuse(p,op,ids:[0]); refuse(p,op,keyed:false)
var tooLarge = local
let block = tooLarge.layers[0].art!.shapes[0].commands
tooLarge.layers[0].art!.shapes[0].commands = Array(repeating:block,count:440).flatMap { $0 }
refuse(tooLarge,op,keyed:false)
var hidden = local
try hidden.layers[0].setInkEdge(shape:0,command:1,hidden:true)
try PointGroupEdit.apply(layerID:hidden.layers[0].id,shape:0,anchors:[],operation:op,time:0,keyed:false,in:&hidden)
let after = hidden.layers[0].art!.shapes[0]
let end = after.commands.firstIndex { ($0.endPoint?.distance(to:dest[2]) ?? 1e10) < 1e-7 }!
verify(after.ink?.hiddenEdges == Array(1...end),"hidden edge remapped to every new segment")
print("PASS D04 EDIT: \(checks) native checks; \(next.art!.shapes[0].commands.count) commands; opening/closing controls and key identity preserved")
let saved = try ProjectiveFixture.emit(vm.project,label:"Native",folder:out)
_ = try ProjectiveFixture.emit(unkeyed,label:"Base",folder:out)
verify(saved == vm.project,"reopen")
print("PASS D04 REOPEN: 2 exact native packs, rebuilt per-frame HTML and SVG")
