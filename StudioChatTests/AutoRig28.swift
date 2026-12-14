import Foundation

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    /// Replace only Vision / PNG cropping. Exercise the same installer, transaction,
    /// planner, controller, preview, approval and history as a cold-start conversation.
    @MainActor static func autoRig28() async throws {
        let oldMulti = ActionApplier.multiRigHandler, oldSingle = ActionApplier.maskProvider
        defer { ActionApplier.multiRigHandler = oldMulti; ActionApplier.maskProvider = oldSingle }
        let width = 64, height = 48
        var alpha = [UInt8](repeating:0,count:width * height)
        for y in 8..<40 {
            for x in 0..<width where (6..<18).contains(x) || (42..<54).contains(x) { alpha[y * width + x] = 255 }
        }
        let mask = ImageMask(width:width,height:height,alpha:alpha)
        let masks = MaskAnalyzer.components(mask)
        guard masks.count == 2 else { check(false,"R19 component fixture"); return }
        let png = APNGEncoder.encode(frames:[.init(rgba:alpha.flatMap { [0,0,$0,$0] },width:width,height:height,delayNum:1,delayDen:24)])
        let crop = APNGEncoder.encode(frames:[.init(rgba:[UInt8](repeating:255,count:12*32*4),width:12,height:32,delayNum:1,delayDen:24)])
        let asset = Asset(name:"photo",pngBase64:png.base64EncodedString())
        let image = Layer(name:"photo",kind:.image,order:1,assetID:asset.id,
                          pivot:Vec2(32,24),bounds:Rect(minX:0,minY:0,maxX:64,maxY:48))
        var base = SampleProject.blank()
        base.assets = [asset]; base.layers = [image]; base.bones = []
        let split = MaskAnalyzer.Instances(masks:masks) { m in
            guard let rect = MaskAnalyzer.analyze(m)?.bounds else { return nil }
            return (crop,rect)
        }
        var native = base
        let ids = try split.split(image,in:&native)
        check(ids.count == 2 && native.layers.count == 3 && native.bones.count == 6,"R19 native count is two actors not six bones")
        check(native.layers[0].visible == false && native.assets[0] == asset,"R19 original retained")
        check(Set(native.bones.map(\.name)).count == 6 && native.layers[1].boundBoneIDs.count == 3 &&
              Set(native.layers[1].boundBoneIDs).isDisjoint(with:native.layers[2].boundBoneIDs),"R19 independent addressable rigs")
        let command = "对 photo 单图自动绑骨"
        var fallback = 0
        ActionApplier.maskProvider = { _,_ in fallback += 1; return masks[0] }
        ActionApplier.multiRigHandler = nil
        ActionApplier.installInstanceRig { layer, p in layer == image && p == base ? split : nil }
        let vm = AppModel(); vm.project = base
        await vm.sendChat(command)
        guard let first = vm.pendingStudioReview else { check(false,"R19 cold chat preview"); return }
        check(first.summary.joined().contains("2 个角色 · 6 根骨骼") && vm.project == base && !vm.history.canUndo,
              "R19 preview gives both independent counts without mutation: \(first.summary)")
        vm.finishStudioReview(first,apply:false)
        check(vm.project == base && !vm.history.canUndo,"R19 cancel")
        await vm.sendChat(command)
        guard let stale = vm.pendingStudioReview else { check(false,"R19 stale preview"); return }
        vm.revision += 1
        vm.finishStudioReview(stale,apply:true)
        check(vm.project == base && !vm.history.canUndo,"R19 stale preview")
        await vm.sendChat(command)
        guard let final = vm.pendingStudioReview else { check(false,"R19 fresh preview"); return }
        vm.finishStudioReview(final,apply:true)
        let after = vm.project
        check(fallback == 0 && after == final.proposed && after.layers[0].visible == false &&
              after.layers.map(\.bounds) == native.layers.map(\.bounds) && after.bones.map(\.name) == native.bones.map(\.name) &&
              vm.history.undoStack.count == 1,"R19 verified approval commits once")
        let loaded = try ProjectFile.decode(JSONEncoder().encode(after))
        check(loaded == after,"R19 save and reopen")
        vm.undo()
        check(vm.project == base && !vm.history.canUndo,"R19 undo")
        var history = vm.history
        check(history.redo(current:vm.project,time:0)?.0 == after,"R19 redo")
        let failure = MaskAnalyzer.Instances(masks:masks) { m in m[6,8] ? split.crop(m) : nil }
        var untouched = base
        do { _ = try failure.split(image,in:&untouched); check(false,"R19 second crop must fail") }
        catch { check(untouched == base,"R19 partial native split rolled back") }
        ActionApplier.installInstanceRig { _,_ in failure }
        let rejected = AppModel(); rejected.project = base
        await rejected.sendChat(command)
        check(rejected.project == base && rejected.pendingStudioReview == nil && !rejected.history.canUndo && fallback == 0,
              "R19 failed extraction must not hide source or bind a merged subject")
        ActionApplier.installInstanceRig { _,_ in MaskAnalyzer.Instances(masks:[masks[0]],crop:split.crop) }
        let single = AppModel(); single.project = base
        await single.sendChat(command)
        guard let one = single.pendingStudioReview else { check(false,"R19 single fallback preview"); return }
        single.finishStudioReview(one,apply:true)
        check(fallback == 1 && single.project.layers.count == 1 && single.project.layers[0].visible &&
              single.project.bones.count == 3,"R19 single fallback preserved")
    }
}
#endif
