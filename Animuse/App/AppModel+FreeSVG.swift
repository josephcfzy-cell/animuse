#if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
import Foundation

extension ArtStudioRender {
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
    @MainActor func runFreeSVG(_ command:FreeSVGStudio.Command,visual:Bool,prompt:String)async {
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
                guard pictures.isEmpty || (visual && type==S.Verdict.self && pictures.count==1) else {throw S.Problem("未获本次原创预览的上传许可。")}
                var correction=""
                for i in 0..<2 {
                    try gate();var request=CloudWire.ChatInput(provider:wire,baseURL:address,apiKey:key,model:model,system:system+correction,user:text)
                    request.generation=generation;request.drawingJSON=true;request.reviewPNGs=pictures
                    let phase = type==S.Plan.self ? "构图" : (type==S.Verdict.self ? "看图复检":"绘制语义组")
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
            switch command {
            case let .start(fmt,brief):
                guard r.job==nil,r.approved==nil else {throw S.Problem("当前任务已有 SVG 稿件；用「继续SVG原画」或新开任务，不覆盖。")}
                status("规划构图、共用定义与原画组")
                let plan=try await S.plan(fmt,brief:brief) { request in
                    try await call(S.Plan.self,request.system,request.user) {
                        try $0.check(fmt);try S.probe($0)
                    }
                }
                r.job = S.Job(master:.init(id:UUID(),brief:brief,plan:plan),userEdit:nil,requiresReview:visual);try f.save(r)
                status("已定 "+String(plan.groups.count)+" 组，后续通常每组一次请求；另计格式重试、授权审片或必要返修")
            case let .retouch(id,note):
                let edit=S.Repair(id:id,note:note)
                if let last=r.last,last.edit==edit,r.job==nil {assistantNote("这次修改已另存，未重复生成。");if last.document != document {openDocument(id:last.document)};return}
                if let job=r.job,job.blocked==nil {guard job.userEdit==edit else {throw S.Problem("当前有未完成任务，请先续作，不覆盖旧进度。")}}
                else {
                    guard let original=r.job?.master ?? r.approved?.master,original.complete,original.groups.contains(where:{$0.id==id}) else {throw S.Problem("当前已接受母版没有指定的组，未读取画布或其他工程。")}
                    r.job=S.Job(master:original.fork(),userEdit:edit,pending:edit,requiresReview:visual);try f.save(r)
                }
            case .resume:
                if r.job==nil,let id=r.last?.document ?? r.approved?.document {assistantNote("原画已交付，未重新请求。");if id != document {openDocument(id:id)};return}
            case .export,.invalid:return
            }
            guard var job=r.job else {throw S.Problem("本任务没有待续 SVG 草稿。")}
            guard !ChatTaskPrivacy.sensitive(job.master.brief,keys:[key,miMoAPIKey]),!FilmAgentStory.requiresOffline(job.master.brief) else {throw S.Problem("原任务要求本机处理，未发送。")}
            if job.reserve==nil {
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
