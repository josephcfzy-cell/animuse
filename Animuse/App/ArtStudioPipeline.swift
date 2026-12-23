import Foundation

extension ArtStudio {
    /// This state machine is also used by the offline transport regression.
    /// No renderer/canvas is accepted from the caller: previews are requested with
    /// the private master alone. A failing repair never changes a committed project.
    @MainActor
    static func run(_ start:Draft, manual:(id:String,intent:String)? = nil, visual:Bool,
                    checked:() throws -> Void,
                    paint:(Draft,Part,String?) async throws -> NativeArtMaster.Block,
                    additive:Bool=false, sculpt:Bool=false,
                    sculptor:((Draft,Part,String) async throws -> Draft)?=nil,
                    patch:((Draft,Part,NativeArtMaster.Pass,String?) async throws -> NativeArtMaster.MarkPatch)?=nil,
                    beforeReview:((Draft) async throws -> Draft)?=nil,
                    preview:(Draft,Part) async throws -> Void,
                    inspect:(Draft,[Part]) async throws -> Verdict,
                    checkpoint:(Draft) throws -> Void,
                    status:(String) -> Void) async throws -> Draft {
        var draft=start
        func gate() throws { try Task.checkCancellation(); try checked() }
        try gate()
        if draft.needsVisualPass && !visual { throw Problem("本稿尚未通过上次要求的视觉复检。请重新同意本次原创画面审片后继续。") }
        func draw(_ part:Part,_ intent:String?,_ persist:Bool) async throws {
            try gate()
            let block=try await paint(draft,part,intent)
            try gate()
            var next=draft
            try next.accept(block,part:part,replacing:intent != nil)
            try await preview(next,part)
            try gate()
            if persist { try checkpoint(next) }
            draft=next
        }
        func add(_ part:Part,_ pass:NativeArtMaster.Pass,_ intent:String?,_ persist:Bool) async throws {
            try gate()
            guard let patch,let previous=draft.master.block(for:part.id) else {throw Problem("当前端未提供分层补笔，原件未改。")}
            guard previous.marks.count<128 else {throw Problem("该部件已满 128 笔，未发起补笔请求。")}
            let delta=try await patch(draft,part,pass,intent);try gate()
            var next=draft;try next.acceptPatch(delta,part:part,pass:pass,previous:previous)
            try await preview(next,part);try gate()
            if persist {try checkpoint(next)}
            draft=next
        }
        func reshape(_ part:Part,_ intent:String) async throws {
            try gate()
            guard let sculptor else {throw Problem("此端不支持逐笔修型，未改动原画。")}
            let next=try await sculptor(draft,part,intent)
            try gate();try await preview(next,part);try gate();draft=next
        }
        if let manual {
            guard draft.complete,let part=draft.plan.parts.first(where:{$0.id==manual.id}) else {
                throw Problem("部件不属于当前已完成的原画，请使用画稿中的英文部件 ID。")
            }
            status((sculpt ? "正在选择并修正原有笔迹「" : (additive ? "正在保留旧线稿补笔「" : "正在整件返修「"))+part.name+"」")
            if sculpt {try await reshape(part,manual.intent)}
            else if additive {try await add(part,.touchUp,manual.intent,false)}
            else {try await draw(part,manual.intent,false)}
        } else {
            for (i,part) in draft.plan.parts.enumerated().dropFirst(draft.master.partIDs.count) {
                status((draft.refinementCursor == nil ? "绘制 " : "构图底稿 ")+"\(i+1)/\(draft.plan.parts.count) · "+part.name)
                try await draw(part,nil,true)
            }
            while let (part,pass)=draft.nextPass {
                let progress=(draft.refinementCursor ?? 0) % draft.plan.parts.count+1
                status("\(pass.label) \(progress)/\(draft.plan.parts.count) · "+part.name)
                try await add(part,pass,nil,true)
            }
        }
        try gate()
        guard draft.complete else { throw Problem("部件尚未画完，未发布工程。") }
        if let beforeReview {draft=try await beforeReview(draft);try gate()}
        if visual {
            // Do not carry permission across sessions. This flag is a requirement,
            // never an authorization, including if the network drops during review.
            draft.needsVisualPass=true
            if manual==nil { try checkpoint(draft) }
            let parts=draft.plan.parts
            let lead=manual.flatMap { edit in parts.first(where:{$0.id==edit.id}) } ?? parts[parts.count/2]
            let highlights=[lead]+parts.filter{$0.id != lead.id}.suffix(1)
            status("审片 · 全图及原尺寸局部")
            var verdict=try await inspect(draft,Array(highlights))
            try gate(); try verdict.check(draft)
            if !verdict.approved {
                guard let id=verdict.target,
                      let part=parts.first(where:{$0.id==id}) else { throw Problem("未取得可执行返修。") }
                // An explicit user repair cannot indirectly allow a second part to change.
                if let manual,manual.id != id { throw Problem("视觉审片指出另一部件有问题，未超出指定范围返修或发布。") }
                status("视觉返修 · "+part.name)
                let (focus,correction)=try verdict.correction(for:part)
                if !additive && sculptor != nil && (sculpt || verdict.issue.map{[Defect.anatomy,.silhouette,.registration,.perspective,.line].contains($0)} == true) {try await reshape(part,correction)}
                else if draft.refinementCursor != nil || additive {try await add(part,.touchUp,correction,false)}
                else {try await draw(part,correction,false)}
                status("复检 · "+part.name+"原尺寸局部")
                verdict=try await inspect(draft,[focus]); try gate(); try verdict.check(draft)
                guard verdict.approved else { throw Problem("返修后的原画仍未通过复检；原工程与先前已保存的草稿未改动。") }
            }
            draft.needsVisualPass=false
        }
        try gate()
        return draft
    }
}
