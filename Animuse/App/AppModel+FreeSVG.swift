#if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
import Foundation

extension ArtStudioRender {
    /// The observation endpoint takes an ORIGINAL master, never AppModel.project, a
    /// URL, a user attachment, or a mutable editor canvas. Local compare uses the
    /// same Metal path at master resolution, never the downsampled review PNG.
    private func studyPixels(_ master:FreeSVGStudio.Master)throws->([UInt8],Int,Int) {
        try Task.checkCancellation()
        let p=try master.project(),w=master.plan.format.width,h=master.plan.format.height
        guard let r=renderer ?? Renderer.make(),r.setupError==nil else {throw FreeSVGStudio.Problem("无法启动观察渲染。")}
        renderer=r;r.prepare(project:p)
        guard let bgra=r.renderBGRA(project:p,time:0,width:w,height:h),bgra.count==w*h*4 else {throw FreeSVGStudio.Problem("原尺寸绘画观察不可用。")}
        return (bgra,w,h)
    }
    func studyPictures(_ master:FreeSVGStudio.Master,window:FreeSVGStudio.Window?)throws->([Data],String) {
        let full=try svgImage(master.project(),upload:true)
        guard let window else {return ([full],"Image 1 = composite.")}
        let (bgra,w,h)=try studyPixels(master)
        let (l,t,r,b)=try window.pixels(w,h),cw=min(384,r-l),ch=min(384,b-t)
        let x=l+(r-l-cw)/2,y=t+(b-t-ch)/2
        var pixels=[UInt8]();pixels.reserveCapacity(cw*ch*4)
        for row in y..<(y+ch) {let offset=(row*w+x)*4;pixels.append(contentsOf:bgra[offset..<(offset+cw*4)])}
        guard let crop=Exporter.pngData(from:pixels,width:cw,height:ch),crop.count<=768*1024 else {throw FreeSVGStudio.Problem("原尺寸局部观察超过预算。")}
        return ([full,crop],"Image 1 = current composite. Image 2 = unscaled crop at canvas pixels [\(x),\(y),\(cw),\(ch)] (x,y,width,height).")
    }
    // Read only the complete generated master; render leave-one-group-out controls locally.
    // No additional image is sent to the model. At most seven 600x800 readbacks per check.
    struct FigureMeasurement {
        let fault:FreeSVGStudio.FigureGuide.Fault?
        var proven:Set<String> = []
        var reveals:[String:[UInt8]] = [:] // temporary local controls, never encoded or uploaded
    }
    func studyFigureFault(_ master:FreeSVGStudio.Master)throws->FigureMeasurement {
        typealias S=FreeSVGStudio
        guard let guide=master.plan.figure else {return .init(fault:nil)}
        try guide.validate(parts:master.plan.groups.map(\.id),format:master.plan.format)
        let w=600,h=800
        guard let engine=renderer ?? Renderer.make(),engine.setupError==nil else {throw S.Problem("人物结构核验需要可用的本机渲染器。")}
        renderer=engine
        func render(_ p:Project)throws->[UInt8] {
            try Task.checkCancellation();engine.prepare(project:p)
            guard let bytes=engine.renderBGRA(project:p,time:0,width:w,height:h),bytes.count==w*h*4 else {throw S.Problem("不能核验结构像素，不将草稿标为通过。")}
            return bytes
        }
        let full=try render(master.project()),covers=guide.pose?.overlaps ?? []
        let marks=Dictionary(uniqueKeysWithValues:guide.marks.map{($0.role,$0)}),hidden=Set(covers.map(\.role))
        let needed=Set(covers.compactMap{marks[$0.role]?.group}).union(covers.map(\.front))
        var hits=[String:S.FigureGuide.Hit](),singles=[String:[UInt8]]()
        let clear=[UInt8](repeating:0,count:full.count)
        for id in Set(guide.marks.map(\.group)).union(needed).sorted() {
            let control=master.groups.count==1 ? clear : try render(master.project(omitting:id))
            if needed.contains(id) {singles[id]=control}
            for mark in guide.marks where mark.group==id && !hidden.contains(mark.role) {
                if let hit=try S.FigureGuide.locate(mark,full:full,without:control,w:w,h:h) {hits[mark.role]=hit}
            }
        }
        var proven=Set<String>()
        var fault:S.FigureGuide.Fault?,doubles=[String:[UInt8]]()
        for cover in covers {
            guard let mark=marks[cover.role],let front=singles[cover.front],let rear=singles[mark.group] else {throw S.Problem("缺少遮挡组。")}
            let key=mark.group+":"+cover.front
            if doubles[key]==nil {doubles[key]=master.groups.count==2 ? clear : try render(master.project(omitting:mark.group,andOmitting:cover.front))}
            guard let both=doubles[key] else {throw S.Problem("缺少双组对照。")}
            switch try S.PoseProof.witness(mark:mark,cover:cover,full:full,minusRear:rear,minusFront:front,minusBoth:both,w:w,h:h) {
            case let .proven(p):hits[mark.role]=p;proven.insert(mark.role)
            case .missingRear:
                if fault==nil {fault = .init(target:mark,reason:"移除前景后仍无法确认该组的后方原画："+mark.at+"。补足真实底稿，保持前景不动。")}
            case .missingCover:
                let m=S.FigureMark(role:"cover-"+mark.role,group:cover.front,pigment:cover.ink,x:mark.x,y:mark.y,r:mark.r)
                if fault==nil {fault = .init(target:m,reason:"后侧底稿存在，但声明的前景色没有在该接触区遮住 "+mark.role+"。仅修前景局部。")}
            }
        }
        return .init(fault:fault ?? guide.diagnose(hits,w:w,h:h),proven:proven,reveals:singles.filter{row in covers.contains(where:{$0.front==row.key})})
    }
    func studyCompare(_ old:FreeSVGStudio.Master,_ next:FreeSVGStudio.Master,window:FreeSVGStudio.Window,allowHiddenChange:Bool=false)throws {
        let (a,w,h)=try studyPixels(old),(b,n,m)=try studyPixels(next)
        guard w==n,h==m else {throw FreeSVGStudio.Problem("候选画幅变化。")}
        try FreeSVGStudio.checkLocalPixels(a,b,width:w,height:h,window:window,requireChange:!allowHiddenChange)
    }
    /// Always the project's own native Metal image, never an SVG/browser snapshot.
    func svgImage(_ p:Project,upload:Bool)throws->Data {
        try Task.checkCancellation()
        guard let r=renderer ?? Renderer.make(),r.setupError==nil else {throw FreeSVGStudio.Problem("无法启动本机原画渲染。")}
        renderer=r;r.prepare(project:p);var edge=upload ? 1120:960
        while edge>=320 {
            let scale=Double(edge)/max(p.canvasWidth,p.canvasHeight),w=max(1,Int((p.canvasWidth*scale).rounded())),h=max(1,Int((p.canvasHeight*scale).rounded()))
            guard let pixels=r.renderBGRA(project:p,time:0,width:w,height:h),pixels.count==w*h*4 else {break}
            guard stride(from:3,to:pixels.count,by:4).contains(where:{pixels[$0] != 0}) else {throw FreeSVGStudio.Problem("本机预览没有任何可见像素，未把空画布当作原画。")}
            guard let png=Exporter.pngData(from:pixels,width:w,height:h) else {break}
            if !upload || png.count<=768*1024 {return png};edge=edge*3/4
        }
        throw FreeSVGStudio.Problem("本机 SVG 原画未能渲染，或授权预览超过发送预算。")
    }
}

extension AppModel {
    @MainActor func runFreeSVG(_ command:FreeSVGStudio.Command,visual:Bool,prompt:String,studyStyle:String?=nil)async {
        typealias S=FreeSVGStudio
        guard let document=docID else {assistantNote("没有可用的独立工程。");return}
        let task=activeChatSessionID,epoch=documentEpoch
        func file(_ id:String)throws->SVGArtworkFile {
            let base=try ArtDraftFile.location(document:id,task:task)
            return try SVGArtworkFile(base.deletingPathExtension().appendingPathExtension("svg-master.json"))
        }
        if command == .export {
            do {
                let p=try file(document).export(document:document,task:task)
                freeSVGDownload = .init(title:p.master.plan.title,data:Data(try p.master.source().utf8))
            } catch {assistantNote((error as? S.Problem)?.reason ?? "本任务没有可导出的已发布 SVG。")};return
        }
        if command == .invalid {assistantNote("用法：SVG艺术原画：描述；SVG修稿：组ID：意见；继续SVG原画；导出SVG母版。");return}
        guard !DirectorRequest.requestsLocalOnly(prompt),!FilmAgentStory.requiresOffline(prompt),!ChatTaskPrivacy.sensitive(prompt,keys:[cloudAPIKey,miMoAPIKey]),
              case .cloud?=taskDestination(effectivePlannerKind),!filmAgent.isRunning,!isRecording,!baking,!inputActive,exportTask==nil,!renderQueue.isRunning else {
            assistantNote("SVG 原画需要本次普通文字指令与可用模型 API；当前不向模型发送内容。");return
        }
        if let style=studyStyle {
            guard visual,(style.isEmpty || S.clean(style,bytes:1200)),!ChatTaskPrivacy.sensitive(style,keys:[cloudAPIKey,miMoAPIKey]),!FilmAgentStory.requiresOffline(style),!DirectorRequest.requestsLocalOnly(style) else {assistantNote("画风约定或本轮图像授权不允许发送。");return}
        }
        let scope=chatCloudScope,config=filmConfigurationID,revisionID=revision,address=cloudBaseURL,key=cloudAPIKey,provider=cloudProvider
        let override=cloudModel.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let model=(override.isEmpty ? CloudWire.pickModel(detectedModels):override),!model.isEmpty else {assistantNote("请在设置中选择可用模型。");return}
        let ctx=S.Context(scope:scope,model:model,document:document,task:task),wire=CloudProvider.resolved(provider,baseURL:address)
        let generation=cloudGeneration(for:model),worker=ArtStudioRender()
        defer {artStudioStatus=nil;artStudioPreview=nil}
        func status(_ t:String){artStudioStatus="自由 SVG · "+t;assistantNote("SVG 原画 · "+t)}
        do {
            let f=try file(document);var r=try f.read(ctx)
            func gate()throws {
                try Task.checkCancellation();try f.check()
                guard docID==document,documentEpoch==epoch,activeChatSessionID==task,revision==revisionID,
                    chatCloudScope==scope,filmConfigurationID==config,effectivePlannerKind == .cloud,
                    cloudBaseURL==address,cloudAPIKey==key,cloudProvider==provider,!baking,!inputActive,!isRecording,exportTask==nil,!renderQueue.isRunning else {throw S.Problem("工程、任务、画布或模型设置已变，停止请求，旧稿保留。")}
            }
            func call<T:Decodable>(_ type:T.Type,_ system:String,_ text:String,_ pictures:[Data]=[],validate:(T)throws->Void)async throws->T {
                let studyImages=studyStyle != nil && visual && (type==S.Group.self || type==S.Finding.self) && (1...2).contains(pictures.count)
                guard pictures.isEmpty || (visual && type==S.Verdict.self && pictures.count==1) || studyImages else {throw S.Problem("未获本次原创预览的上传许可。")}
                var correction=""
                for i in 0..<2 {
                    try gate();var request=CloudWire.ChatInput(provider:wire,baseURL:address,apiKey:key,model:model,system:system+correction,user:text)
                    request.generation=generation;request.drawingJSON=true;request.reviewPNGs=pictures
                    let phase = type==S.Plan.self ? "构图" : ((type==S.Verdict.self || type==S.Finding.self) ? "看图复检":"绘制语义组")
                    DiagLog.note("SVG原画",phase+" · 请求模型 "+model+" · 协议 "+wire.rawValue+" · 第 "+String(i+1)+" 次")
                    let answer:String
                    do {answer=try await FilmCloudPlanner.text(request,budget:.artwork)}
                    catch FilmRequestError.status(let code) where !pictures.isEmpty && [400,415,422].contains(code) {throw S.Problem("模型服务拒绝图像（HTTP "+String(code)+"）；不重复发送，也不伪称通过。")}
                    try gate();guard answer.utf8.count<=192*1024 else {throw S.Problem("模型本组回答过大。")}
                    do {
                        let v=try JSONDecoder().decode(type,from:Data(answer.utf8));try validate(v)
                        DiagLog.note("SVG原画",phase+" · 已收到并通过本阶段校验 · "+model)
                        return v
                    }
                    catch is CancellationError {throw CancellationError()}
                    catch {
                        let reason=(error as? S.Problem)?.reason ?? "模型回答缺少要求的 JSON 或原生 SVG 结构。"
                        if i==1 || !pictures.isEmpty {throw S.Problem(reason)}
                        correction="\nA native constraint rejected this stage. "+reason+" Return only the corrected JSON for the same assignment. Do not substitute a bitmap."
                    }
                };throw S.Problem("没有完整回答。")
            }
            try gate()
            let complex:Bool
            if case .complexPose = command {complex=true} else {complex=false}
            let structured:Bool,operation:S.Command
            if case let .figure(brief)=command {
                guard studyStyle != nil,visual else {throw S.Problem("人物结构原画仅在独立授权的「边画边看并精修」中运行。")}
                structured=true;operation = .start(.portrait,brief)
            } else if case let .complexPose(brief)=command {
                guard studyStyle != nil,visual else {throw S.Problem("复杂姿势原画仅能在边画边看授权模式开始。")}
                structured=true;operation = .start(.portrait,brief)
            } else {structured=false;operation=command}
            switch operation {
            case let .start(fmt,brief):
                guard r.job==nil,r.approved==nil else {throw S.Problem("当前任务已有 SVG 稿件；用「继续SVG原画」或新开任务，不覆盖。")}
                status("规划构图、共用定义与原画组")
                var plan=try await S.plan(fmt,brief:brief) { request in
                    var system=request.system,user=request.user
                    if let style=studyStyle {
                        system += "\nReturn an additional direction object {line,values,space,identity,light}: each a concrete succinct string to LOCK for every group/review. Name measurable landmarks, viewpoint, depth/contacts and key shadow logic. Each groups entry must have focus:{x,y,w,h} in integer thousandths of canvas from top left, a valid box around its most important relationship, not uniformly the whole image. Do not supply pinnedStyle."
                        if !style.isEmpty {user+="\nOwner's project visual direction: "+style}
                    }
                    if structured {system+="\n"+S.FigureGuide.prompt}
                    if complex {system+="\n"+S.PoseProof.prompt}
                    return try await call(S.Plan.self,system,user) {
                        try $0.check(fmt);try S.probe($0)
                        if studyStyle != nil {try $0.checkStudy()}
                        if complex && $0.figure?.pose==nil {throw S.Problem("复杂姿势需要双侧结构与前后遮挡计划。")}
                        if !complex && $0.figure?.pose != nil {throw S.Problem("普通人物结构不接受额外双侧控制。")}
                        if structured && $0.figure==nil {throw S.Problem("人物结构原画必须从可验证的结构计划开始。")}
                    }
                }
                if !structured {plan.figure=nil}
                plan.pinnedStyle=studyStyle.flatMap{$0.isEmpty ? nil:$0}
                if studyStyle==nil {plan.direction=nil}
                r.job = S.Job(master:.init(id:UUID(),brief:brief,plan:plan),userEdit:nil,requiresReview:visual)
                if studyStyle != nil {r.job?.study=S.StudyLedger()}
                try f.save(r)
                status("已定 "+String(plan.groups.count)+" 组，后续通常每组一次请求；另计格式重试、授权审片或必要返修")
            case let .retouch(id,note):
                let edit=S.Repair(id:id,note:note)
                if let last=r.last,last.edit==edit,r.job==nil {assistantNote("这次修改已另存，未重复生成。");if last.document != document {openDocument(id:last.document)};return}
                if let job=r.job,job.blocked==nil {guard job.userEdit==edit else {throw S.Problem("当前有未完成任务，请先续作，不覆盖旧进度。")}}
                else {
                    guard let original=r.job?.master ?? r.approved?.master,original.complete,original.groups.contains(where:{$0.id==id}) else {throw S.Problem("当前已接受母版没有指定的组，未读取画布或其他工程。")}
                    if original.plan.figure != nil {status("另存普通局部修稿，不继承此前的人物结构验收。")}
                    r.job=S.Job(master:original.fork(asOrdinaryRevision:true),userEdit:edit,pending:edit,requiresReview:visual);try f.save(r)
                }
            case .resume:
                if r.job==nil,let id=r.last?.document ?? r.approved?.document {assistantNote("原画已交付，未重新请求。");if id != document {openDocument(id:id)};return}
            case .figure,.complexPose,.export,.invalid:return
            }
            guard var job=r.job else {throw S.Problem("本任务没有待续 SVG 草稿。")}
            guard !ChatTaskPrivacy.sensitive(job.master.brief,keys:[key,miMoAPIKey]),!FilmAgentStory.requiresOffline(job.master.brief) else {throw S.Problem("原任务要求本机处理，未发送。")}
            guard (job.study != nil) == (studyStyle != nil) else {throw S.Problem("观察草稿需在专用菜单重新授权；普通草稿不能升级为上传历史画面的观察稿。")}
            if job.study != nil,(job.master.plan.pinnedStyle ?? "") != studyStyle {
                throw S.Problem("本工程的画风约定与开稿时不同，未向模型发送旧约定。请恢复开稿时的约定再续作，或新开任务。")
            }
            if job.reserve==nil,job.study != nil {
                var underlay:(front:String,source:[UInt8],window:S.Window)?=nil
                job=try await S.studyDraw(job,authorized:studyStyle != nil && visual,gate:gate,paint:{ m,part,intent,focus in
                    let input=try S.groupRequest(m,part:part,revision:intent)
                    var images=[Data](),user=input.user
                    if let pinned=m.plan.pinnedStyle {user+="\nOwner-approved project visual direction: "+pinned}
                    if let focus {
                        let observation=try await worker.studyPictures(m,window:focus);try gate()
                        images=observation.0;user+="\n"+observation.1+" This is UNFINISHED. Observe existing lines, contacts, lighting and masses; fill only your assigned group. Do not trace the image."
                    }
                    return try await call(S.Group.self,input.system,user,images) {g in var trial=m;try trial.accept(g,as:part.id,replacing:intent != nil)}
                },inspect:{ m,previous in
                    let measured=try await worker.studyFigureFault(m);try gate()
                    let fault=measured.fault
                    var verifiedHidden:Bool?=nil
                    if let prior=underlay {
                        guard let revealed=measured.reveals[prior.front] else {throw S.ProtectedRetake(reason:"返修未能重建同一遮挡对照。")}
                        do {try S.checkLocalPixels(prior.source,revealed,width:600,height:800,window:prior.window)}
                        catch let failure as S.Problem {throw S.ProtectedRetake(reason:failure.reason)}
                        if let role=previous?.structureRole {verifiedHidden=measured.proven.contains(role)} else {verifiedHidden=false}
                        underlay=nil
                    }
                    let observation=try await worker.studyPictures(m,window:previous?.window);try gate()
                    var user=m.brief+"\nLocked visual contract: "+(m.plan.direction?.note ?? "")+"\nProject direction: "+(m.plan.pinnedStyle ?? "")+"\n"+observation.1
                    user+="\nPainter order and intended structure: "+m.plan.groups.map{$0.id+": "+$0.note}.joined(separator:" | ")
                    if let previous {user+="\nRecheck this previous defect AND regressions across the entire composite: "+(previous.note ?? "")}
                    if let figure=m.plan.figure {
                        user+="\nLocked projected construction sheet: "+figure.description()
                        user+="\nLocal paint-evidence check: "+(fault?.reason ?? "Measured anchors and projected segments pass. Independently inspect anatomy, pose, perspective, identity and embedded locator-dot cheating; technical checks do not prove drawing quality.")
                    }
                    if let verifiedHidden {user+="\nLocal reveal-control check for previous hidden anatomy: "+(verifiedHidden ? "passed" : "failed")+". You have not been sent the revealed picture. Judge the visible composite for regressions; the host verifies the hidden repair."}
                    var review=try await call(S.Finding.self,S.Finding.contract,user,observation.0) {try $0.validate(m,afterRepair:previous != nil)}
                    if let verifiedHidden {review.resolvedPrevious=verifiedHidden}
                    let decision=S.Finding.enforcing(fault,on:review,previous:previous)
                    if let role=decision.structureRole,let cover=m.plan.figure?.pose?.overlaps.first(where:{$0.role==role}),
                       let before=measured.reveals[cover.front],let window=decision.window {
                        underlay=(cover.front,before,window)
                    }
                    return decision
                },verifyLocal:{ old,next,window in try await worker.studyCompare(old,next,window:window,allowHiddenChange:underlay != nil) },
                preview:{ project in let pixels=try await worker.svgImage(project,upload:false);try gate();self.artStudioPreview=pixels },
                checkpoint:{ next in r.job=next;try f.save(r)},status:status)
            } else if job.reserve==nil {
                job=try await S.draw(job,visual:visual,gate:gate,generate:{ m,p,intent in
                    let input=try S.groupRequest(m,part:p,revision:intent)
                    return try await call(S.Group.self,input.system,input.user) {g in var trial=m;try trial.accept(g,as:p.id,replacing:intent != nil)}
                },preview:{ project in
                    let p=try await worker.svgImage(project,upload:false);try gate();self.artStudioPreview=p
                },inspect:{ m,id in
                    let image=try await worker.svgImage(m.project(only:id),upload:true);try gate()
                    let choices=id ?? m.plan.groups.map(\.id).joined(separator:",")
                    let brief=m.brief+"\nArt direction: "+m.plan.look+"\nAllowed group(s): "+choices+(id==nil ? "\nFull NEW illustration.":"\nOnly the isolated newly redrawn group; do not critique missing background or neighbouring art.")
                    return try await call(S.Verdict.self,S.Verdict.contract,brief,[image]) {try $0.validate(m,only:id)}
                },checkpoint:{ next in r.job=next;try f.save(r)},status:status)
            }
            try gate();let deliver=try f.publish(job,record:&r,library:ProjectStore.library,destination:file)
            guard activatePublishedDocument(deliver,carryingChat:true) else {throw S.Problem("SVG 工程已另存；重复「继续SVG原画」可打开。")}
            assistantNote("已另存可编辑 SVG 原画「"+job.master.plan.title+"」。矢量母版已保存；若使用了本机细节，导出 SVG 会包含实际展开的可编辑路径。发「导出SVG母版」可存到文件。组："+job.master.groups.map(\.id).joined(separator:"、")+"。当前画布和手工改稿没有作为模型参考。")
        } catch {
            guard documentEpoch==epoch,activeChatSessionID==task else {return}
            assistantNote(Task.isCancelled || error is CancellationError ? "SVG 原画已暂停，已接受分组保留。":((error as? S.Problem)?.reason ?? (error as? FilmRequestError)?.localizedDescription ?? "SVG 处理失败，工程未被覆盖。")+" 可用「继续SVG原画」查看进度。")
        }
    }
}
#endif
