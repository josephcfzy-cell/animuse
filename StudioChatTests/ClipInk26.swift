import Foundation

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func clipInk26() async throws {
        let base = try ClipInkFixture26.base()
        let layer = base.layers[0]
        let guide = StudioDeviceBrief.make(prompt:ClipInkFixture26.prompt,context:PlannerContext(project:base))
        check(guide?.instructions.contains("clip_ink") == true,"D19 clip-ink model contract and bounded prompt selection")
        let declared = try PlanParser.parse(ClipInkFixture26.wire)
        let local = try await builtin(ClipInkFixture26.prompt,base)
        check(local.actions == declared.actions && local.actions.count == 2,"D19 two native liquid actions, local/typed agree")
        let native = AppModel(); native.project = base
        for i in 2...3 {
            try native.arrangeLiquidShape(layerID:layer.id,index:i,operation:.clipInk,rounding:0,hollow:false)
        }
        check(native.project.layers[0].pointAnimation == layer.pointAnimation,"D19 mode preserves source key ids")
        for prompt in [ClipInkFixture26.prompt,"工具调用 " + ClipInkFixture26.wire] {
            let app = AppModel(); app.project = base
            await app.sendChat(prompt)
            guard let cancelled = app.pendingStudioReview else {
                check(false,"D19 clip-ink proposal via conversation: \(app.notices)")
                continue
            }
            check(app.project == base && !app.history.canUndo && cancelled.summary.contains { $0.contains("裁剪保留笔触") },
                  "D19 named review, original scene untouched")
            app.finishStudioReview(cancelled,apply:false)
            app.finishStudioReview(cancelled,apply:true)
            check(app.project == base && !app.history.canUndo,"D19 cancellation is final")
            await app.sendChat(prompt)
            guard let review = app.pendingStudioReview else { check(false,"D19 no regenerated clip review"); continue }
            app.finishStudioReview(review,apply:true)
            app.finishStudioReview(review,apply:true)
            check(app.project == native.project && app.project == review.proposed,"D19 native and reviewed results agree")
            check(app.history.undoStack.count == 1 && app.lastStudioReceipt?.tools == ["liquid_shape","liquid_shape"],
                  "D19 both modes committed with one undo")
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            defer { try? FileManager.default.removeItem(at:directory) }
            let pack = directory.appendingPathComponent("RetainedClip.animuse-pack")
            try ProjectPack.save(app.project,audioURL:nil,to:pack)
            let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
            check(reopened == app.project && reopened.layers[0].pointAnimation == layer.pointAnimation,"D19 editable pack reopens")
            // A terminal pose is editable at t == duration. SVG only exports
            // actual exposure frames: [0, duration), i.e. F0 ... F23 here.
            guard let count = reopened.frameClock.count(seconds:reopened.duration), count == 24 else {
                check(false,"D19 fixture must have 24 exposures"); continue
            }
            for f in [count-1,0,12,21,8,count-1,count] {
                let t = reopened.frameClock.seconds(f)
                let a = RenderInputs.pointFrame(layer:reopened.layers[0],pose:Pose(project:reopened,time:t))
                let b = RenderInputs.pointFrame(layer:native.project.layers[0],pose:Pose(project:native.project,time:t))
                check(a != nil && a?.art == b?.art,"D19 reopened conversation versus native at frame \(f)")
                if f == count {
                    do {
                        _ = try StandaloneSVG.encode(reopened,time:t)
                        check(false,"D19 SVG must not add an extra exposure at the end")
                    } catch FrameDeliveryProblem.range {
                        check(t == reopened.duration,"D19 terminal pose is outside the SVG exposure range")
                    }
                    continue
                }
                let still = try StandaloneSVG.encode(reopened,time:t)
                check(String(decoding:still,as:UTF8.self).contains("#E2FBFF"),"D19 actual SVG keeps closed source pen at \(f)")
            }
            app.undo()
            check(app.project == base,"D19 reviewed edits undo in one step")
            await app.sendChat("液态形状 雨幕 2 裁剪保留笔触；液态形状 雨幕 8 裁剪保留笔触")
            check(app.project == base && app.pendingStudioReview == nil,"D19 whole invalid route remains atomic")
        }
    }
}
#endif
