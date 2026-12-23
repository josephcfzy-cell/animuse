import Foundation

extension ArtStudio {
    /// This state machine is also used by the offline transport regression.
    /// No renderer/canvas is accepted from the caller: previews are requested with
    /// the private master alone. A failing repair never changes a committed project.
    @MainActor
    static func run(_ start:Draft, manual:(id:String,intent:String)? = nil, visual:Bool,
                    checked:() throws -> Void,
                    paint:(Draft,Part,String?) async throws -> NativeArtMaster.Block,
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
        if let manual {
            guard draft.complete,let part=draft.plan.parts.first(where:{$0.id==manual.id}) else {
                throw Problem("部件不属于当前已完成的原画，请使用画稿中的英文部件 ID。")
            }
            status("正在局部返修「"+part.name+"」")
            try await draw(part,manual.intent,false)
        } else {
            for (i,part) in draft.plan.parts.enumerated().dropFirst(draft.master.partIDs.count) {
                status("绘制 \(i+1)/\(draft.plan.parts.count) · "+part.name)
                try await draw(part,nil,true)
            }
        }
        try gate()
        guard draft.complete else { throw Problem("部件尚未画完，未发布工程。") }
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
                try await draw(part,correction,false)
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
