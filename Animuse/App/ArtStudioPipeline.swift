import Foundation

extension ArtStudio {
    /// A lighting verdict cannot authorize changing the brow pose, outline, mouth,
    /// gaze, rig or even a single native path, regardless of the repair transport.
    static func preserveFaceActing(_ old:Draft,_ next:Draft,after verdict:Verdict)throws {
        guard let h=old.headChart,(h.relief != nil || h.optics != nil),verdict.target==h.part,
              let reason=verdict.issue,[Defect.light,.contrast,.palette,.material].contains(reason) else {return}
        guard let a=old.master.block(for:h.part),let b=next.master.block(for:h.part),a.marks.count==b.marks.count,
              a.clip==b.clip,a.pivot==b.pivot,a.anchors==b.anchors,old.master.partIDs==next.master.partIDs,
              old.master.partIDs.filter({$0 != h.part}).allSatisfy({old.master.block(for:$0)==next.master.block(for:$0)}) else {throw Problem("面部明暗返修改变了原稿结构。")}
        let permitted=Set(h.reliefStart..<(h.reliefStart+(h.relief?.sites.count ?? 0))).union(h.opticalSlots.values.flatMap{$0})
        for i in a.marks.indices {
            let x=a.marks[i],y=b.marks[i]
            if x==y {continue}
            guard permitted.contains(i),x.path==y.path,x.fill==y.fill,x.stroke==y.stroke,x.width==y.width,x.points==y.points,
                  x.brush==y.brush,x.pressure==y.pressure,x.pathPressure==y.pathPressure,x.seed==y.seed,x.angle==y.angle,x.spacing==y.spacing,
                  x.gradient?.kind==y.gradient?.kind,x.gradient?.from==y.gradient?.from,x.gradient?.to==y.gradient?.to,
                  x.gradient?.radius==y.gradient?.radius,x.gradient?.stops.map(\.color)==y.gradient?.stops.map(\.color) else {throw Problem("明暗修稿不得改五官、原轮廓、颜料或灯的朝向。")}
        }
    }

    /// This state machine is also used by the offline transport regression.
    /// No renderer/canvas is accepted from the caller: previews are requested with
    /// the private master alone. A failing repair never changes a committed project.
    @MainActor
    static func run(_ start:Draft, manual:(id:String,intent:String)? = nil, visual:Bool,
                    studyHooks:StudyHooks?=nil, checked:() throws -> Void,
                    paint:(Draft,Part,String?) async throws -> NativeArtMaster.Block,
                    additive:Bool=false, sculpt:Bool=false,
                    sculptor:((Draft,Part,String) async throws -> Draft)?=nil,
                    patch:((Draft,Part,NativeArtMaster.Pass,String?) async throws -> NativeArtMaster.MarkPatch)?=nil,
                    beforeReview:((Draft) async throws -> Draft)?=nil,
                    faceSource:((Draft,Part,NativeArtMaster.Block)throws->FaceSource?)?=nil,
                    preview:(Draft,Part) async throws -> Void,
                    inspect:(Draft,[Part]) async throws -> Verdict,
                    checkpoint:(Draft) throws -> Void,
                    status:(String) -> Void) async throws -> Draft {
        var draft=start
        func gate() throws { try Task.checkCancellation(); try checked() }
        try gate()
        guard (draft.study != nil)==(studyHooks != nil) else {throw Problem("原生观察稿必须另行授权；不能用普通完稿审片代替。")}
        if let ledger=draft.study {
            guard ledger.valid,!ledger.blocked,visual,manual==nil,draft.refinementCursor != nil,let proof=draft.plan.proof else {throw Problem("原生观察草稿或预算不适用；已保留原稿。")}
            try proof.validate(draft.kind,draft.plan.parts)
        }
        if let auto=draft.automaticPortrait,auto.phase != .drawing {
            // First-stage approval and all consumed allowances are already in the checkpoint.
            // Returning here avoids replaying a completed structural review on resume.
            try auto.check(draft);return draft
        }
        func observe(_ next:Part)async throws {
            guard let hooks=studyHooks,let bit=StudyLedger.stage(draft),var receipt=draft.study,receipt.observed & bit == 0 else {return}
            receipt.observed |= bit;draft.study=receipt;try gate();try checkpoint(draft)
            try await hooks.observe(draft,next);try gate()
        }
        if draft.needsVisualPass && !visual { throw Problem("本稿尚未通过上次要求的视觉复检。请重新同意本次原创画面审片后继续。") }
        func draw(_ part:Part,_ intent:String?,_ persist:Bool) async throws {
            try gate()
            let block=try await paint(draft,part,intent)
            try gate()
            var next=draft
            try next.accept(block,part:part,replacing:intent != nil)
            if let head=next.headChart,head.hasSource,part.id==head.part {
                guard intent==nil,let receipt=try faceSource?(next,part,block) else {throw Problem("不能脱离原笔迹或前发来源重画这个表演头部。")}
                next.faceSource=receipt
            }
            try next.validateFaceSource()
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
                // A base already supplied by the original head response is local.
                // Do not queue pictures for a call that cannot consume them or let
                // a pending crop leak to the following unrelated paint request.
                if draft.faceSource?.fringe?.id != part.id {try await observe(part)}
                try await draw(part,nil,true)
            }
            while let (part,pass)=draft.nextPass {
                let progress=(draft.refinementCursor ?? 0) % draft.plan.parts.count+1
                status("\(pass.label) \(progress)/\(draft.plan.parts.count) · "+part.name)
                if let head=draft.headChart,head.part==part.id {
                    // The compact first request already paints skin, contours, irises,
                    // eyelids and material planes. Never stack generic second eyes on it.
                    guard draft.master.block(for:part.id)?.marks.count==head.count,let n=draft.refinementCursor else {throw Problem("已构形的整脸底稿不完整。")}
                    draft.refinementCursor=n+1;try gate();try checkpoint(draft)
                } else {try await observe(part);try await add(part,pass,nil,true)}
            }
        }
        try gate()
        guard draft.complete else { throw Problem("部件尚未画完，未发布工程。") }
        if let beforeReview {draft=try await beforeReview(draft);try gate()}
        if let hooks=studyHooks,var receipt=draft.study,let proof=draft.plan.proof {
            // Persist only the accepted full base + consumed budget, never speculative artwork.
            let base=draft
            func reserve()throws {var saved=base;saved.study=receipt;saved.needsVisualPass=true;try gate();try checkpoint(saved)}
            func stop(_ reason:String)throws->Never {receipt.blocked=true;try reserve();throw Problem(reason+" 未发布候选，完整底稿仍保留。")}
            var prior:Verdict?,lastFailed:Set<Int>?,lastTarget:Int?
            var detail=draft.plan.parts.first(where:{$0.id==draft.automaticPortrait?.aim.lead}) ?? draft.plan.parts[draft.plan.parts.count/2]
            while receipt.reviews<3 {
                receipt.reviews+=1;try reserve();status("原生整图结构与画风复检 "+String(receipt.reviews)+"/3")
                let (read,failed)=try await hooks.review(draft,detail,prior);try gate()
                try read.verdict.check(draft)
                guard failed.allSatisfy({proof.nodes.indices.contains($0) || draft.plan.street?.finding($0) != nil || draft.plan.lake?.finding($0) != nil || draft.headChart?.finding($0) != nil}) else {throw Problem("结构复核目标不在锁定的原生约定内。")}
                let faults=Set(failed)
                if prior != nil {
                    if read.priorFixed != true || !(lastFailed.map{faults.isSubset(of:$0)} ?? false) || (lastTarget.map{faults.contains($0)} ?? false) {
                        try stop("上一处缺陷未修好，或先前通过的结构出现倒退。")
                    }
                }
                let local=failed.first
                let verdict=local.flatMap{draft.headChart?.finding($0) ?? draft.plan.street?.finding($0) ?? draft.plan.lake?.finding($0)} ?? local.map{proof.finding($0,kind:draft.kind)} ?? read.verdict
                if verdict.approved {
                    draft.study=receipt;draft.needsVisualPass=false
                    if var auto=draft.automaticPortrait {
                        guard let choice=read.focus else {throw Problem("缺少自动人物底稿的取舍。")}
                        try choice.check(draft.plan);auto.choice=choice;auto.phase = .selected;draft.automaticPortrait=auto
                        try auto.check(draft);try gate();try checkpoint(draft)
                    }
                    return draft
                }
                guard receipt.fixes<2,receipt.reviews<3,let id=verdict.target,let part=draft.plan.parts.first(where:{$0.id==id}),let sculptor else {
                    try stop("本次原生精修已用完允许的返修或复检次数。")
                }
                let (focus,note)=try verdict.correction(for:part)
                let window=StudyWindow(focus:focus,width:draft.kind.width,height:draft.kind.height)
                receipt.fixes+=1;try reserve();status("原生局部逐笔精修 "+String(receipt.fixes)+"/2 · "+id)
                let candidate=try await sculptor(draft,focus,note+"\nChange selected existing marks ONLY inside native rect "+window.label+". Preserve all paint outside it.");try gate()
                try preserveFaceActing(draft,candidate,after:verdict)
                guard candidate.master.partIDs==draft.master.partIDs,candidate.master.partIDs.filter({$0 != id}).allSatisfy({candidate.master.block(for:$0)==draft.master.block(for:$0)}) else {try stop("未经指定的原生部件发生变化。")}
                do {try await hooks.protect(draft,candidate,window)} catch let v as Problem {try stop(v.message)}
                try gate();draft=candidate;detail=focus;lastTarget=local;lastFailed=faults;prior=verdict
            }
            try stop("没有剩余的整图复检次数。")
        }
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
                let approvedBase=draft
                if !additive && sculptor != nil && (sculpt || ((draft.headChart?.relief != nil || draft.headChart?.optics != nil) && draft.headChart?.part==id) || verdict.issue.map{[Defect.anatomy,.silhouette,.registration,.perspective,.line].contains($0)} == true) {try await reshape(focus,correction)}
                else if draft.refinementCursor != nil || additive {try await add(part,.touchUp,correction,false)}
                else {try await draw(part,correction,false)}
                try preserveFaceActing(approvedBase,draft,after:verdict)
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

extension ArtStudio {
    struct StudyReview:Decodable {let verdict:Verdict,priorFixed:Bool?;var focus:FocalChoice?=nil}
    struct StudyHooks {
        let observe:(Draft,Part) async throws -> Void
        let review:(Draft,Part,Verdict?) async throws -> (StudyReview,[Int])
        let protect:(Draft,Draft,StudyWindow) async throws -> Void
    }
}
