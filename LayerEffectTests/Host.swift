import Foundation

/// Hosts only the controls that would otherwise need a UIKit window.
final class AppModel {
    enum Selection { case none, layer(UUID) }
    var project = LayerEffectFixture.source(), currentTime = 0.0, selection = Selection.none
    var history = History(), failures:[String] = []
    func mutate(label:String,coalesce:Double = 0.6,_ change:(inout Project)->Void) {
        history.record(current:project,time:currentTime,label:label,coalesce:coalesce)
        change(&project)
    }
    func pause() {}
    func scrub(to time:Double) { currentTime = time }
    func showToast(_ text:String,error:Bool) { failures.append(text) }
}

@main enum LayerEffectCheck {
    static func main() throws {
        let vm = AppModel(), folder = URL(fileURLWithPath:CommandLine.arguments[1])
        let slots = LayerEffects.Slot.allCases
        let before = vm.project
        for i in slots.indices {
            vm.selection = .layer(before.layers[i].id)
            vm.currentTime = 0
            vm.recordEffect(slots[i],mode:i == 2 ? .smooth : .linear)
            vm.editEffects { e in
                switch i {
                case 0:e.shadow = true; e.shadowBlur = 2; e.shadowOffset = Vec2(-24,12); e.shadowColorHex = "#FF0000"
                case 1:e.glow = true; e.glowRadius = 4; e.glowColorHex = "#0000FF"
                case 2:e.outline = true; e.outlineWidth = 2; e.outlineColorHex = "#FF00FF"
                default:e.blur = 0
                }
            }
            vm.currentTime = 1
            vm.editEffects { e in
                switch i {
                case 0:e.shadowOffset.x = 24; e.shadowColorHex = "#FFFF00"
                case 1:e.glowRadius = 24; e.glowColorHex = "#00FFFF"
                case 2:e.outlineWidth = 12; e.outlineColorHex = "#00FF00"
                default:e.blur = 16
                }
            }
            if i == 0 { vm.recordEffect(.shadow,mode:.hold) }
        }
        precondition(vm.failures.isEmpty && LayerEffectFixture.verify(vm.project))
        let original = vm.project
        var stacked = LayerEffects()
        for layer in original.layers {
            for key in layer.effectSettings.keys ?? [] { try stacked.put(key) }
        }
        precondition(stacked.keys?.count == 8 && stacked.sampled(at:0.5).blur == 8)
        let blended = stacked.staticSample(at:0.5)
        precondition(blended.glow && blended.shadow && blended.outline && !blended.animated)
        try stacked.mapEffectTimes { $0*2 }
        precondition(stacked.staticSample(at:1) == blended)
        let backup = stacked
        precondition((try? stacked.mapEffectTimes { _ in 0 }) == nil && backup == stacked)
        var stackProject = original
        stackProject.layers = [original.layers[1]]
        stackProject.layers[0].effects = stacked
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try StandaloneSVG.encode(stackProject,time:1).write(to:folder.appendingPathComponent("Stack.svg"))
        try HTMExport.encode(project:stackProject,audio:nil,options:.init(fps:24)).write(
            to:folder.appendingPathComponent("Stack.html"),atomically:true,encoding:.utf8)
        vm.currentTime = 0.5
        vm.recordEffect(.blur,mode:.hold)
        vm.editEffects { $0.blur = 27 }
        precondition(vm.project.layers[3].effectSettings.sampled(at:0.99).blur == 27)
        vm.recordEffect(.blur,mode:.hold,remove:true)
        precondition(vm.project == original)
        let n = vm.history.undoStack.count
        vm.recordEffect(.blur,mode:.linear,remove:true)
        vm.editEffects { $0.blur = 65 }
        precondition(vm.project == original && vm.history.undoStack.count == n && vm.failures.count == 2)
        let data = try JSONEncoder().encode(original)
        var obj = try JSONSerialization.jsonObject(with:data) as! [String:Any]
        var layers = obj["layers"] as! [[String:Any]]
        var e = layers[0]["effects"] as! [String:Any], keys = e["keys"] as! [[String:Any]]
        keys[1]["time"] = 0
        e["keys"] = keys; layers[0]["effects"] = e; obj["layers"] = layers
        let invalid = try JSONSerialization.data(withJSONObject:obj)
        precondition((try? ProjectFile.decode(invalid)) == nil)
        var legacy = LayerEffects()
        legacy.glow = true
        let legacyData = try JSONEncoder().encode(legacy)
        let restored = try JSONDecoder().decode(LayerEffects.self,from:legacyData)
        precondition(legacy == restored && !String(decoding:legacyData,as:UTF8.self).contains("keys"))
        print("PASS L11 EDIT: Properties controller writes 8 independent keys, 30 reverse frame samples × 4 render inputs, hold/delete, invalid import/edit and legacy payload.")
        let saved = try LayerEffectFixture.write(original,folder:folder,label:"Editor")
        precondition(saved == original && LayerEffectFixture.verify(saved))
        vm.project = saved
        vm.editEffects { $0.blur = 22 }
        precondition(vm.project.layers[3].effects?.keys?.count == 3)
        guard let (undo,_) = vm.history.undo(current:vm.project,time:vm.currentTime) else { fatalError() }
        precondition(undo == original)
        print("PASS L11 REOPEN: editable pack reopened, inserted a new blur key, undo restores all four tracks.")
    }
}
