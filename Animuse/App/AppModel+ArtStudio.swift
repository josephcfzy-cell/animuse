#if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
import Foundation
import CoreGraphics

/// No references to AppModel.project, the editor renderer, attachments, or device photos.
/// PNGs can therefore only originate in a normalized master for this task.
actor ArtStudioRender {
    var renderer:Renderer?
    func pictures(_ draft:ArtStudio.Draft,details:[ArtStudio.Part]) throws -> [Data] {
        try pictures(master:draft.master,kind:draft.kind,details:details)
    }
    func thumbnail(_ rough:ArtStudio.Rough,kind:ArtStudio.Kind,id:String)throws->Data {
        guard let pic=try pictures(master:rough.master(kind,id:id),kind:kind,details:[]).first else {throw ArtStudio.Problem("小稿渲染失败。")};return pic
    }
    private func pictures(master:NativeArtMaster,kind:ArtStudio.Kind,details:[ArtStudio.Part])throws->[Data] {
        try Task.checkCancellation()
        guard details.count <= 2,let r=renderer ?? Renderer.make(),r.setupError==nil else { throw ArtStudio.Problem("无法启动原画渲染。") }
        renderer=r
        let project=try master.project()
        let w=kind.width,h=kind.height
        r.prepare(project:project)
        var size=640,overview:Data?
        while size>=256 {
            let ratio=Double(size)/Double(max(w,h))
            let pw=max(1,Int((Double(w)*ratio).rounded())),ph=max(1,Int((Double(h)*ratio).rounded()))
            guard let bytes=r.renderBGRA(project:project,time:0,width:pw,height:ph),
                  let png=Exporter.pngData(from:bytes,width:pw,height:ph) else { break }
            // The upload envelope does not apply to text-only local preview.
            if details.isEmpty || png.count<=768*1024 {overview=png;break}
            size=size*3/4
        }
        guard let full=overview else { throw ArtStudio.Problem("原画全图无法生成或超过发送上限。") }
        guard !details.isEmpty else { return [full] }
        // Render the full native canvas BEFORE extracting windows; never enlarge a thumbnail.
        guard let pixels=r.renderBGRA(project:project,time:0,width:w,height:h),pixels.count==w*h*4 else {
            throw ArtStudio.Problem("无法取得母版原尺寸画面，未使用缩略图替代。")
        }
        var result=[full]
        for part in details {
            let side=min(384,min(w,h)),x=min(w-side,max(0,w*part.x/100-side/2)),y=min(h-side,max(0,h*part.y/100-side/2))
            var crop=[UInt8]();crop.reserveCapacity(side*side*4)
            for row in y..<(y+side) {
                let start=(row*w+x)*4;crop.append(contentsOf:pixels[start..<(start+side*4)])
            }
            guard let pic=Exporter.pngData(from:crop,width:side,height:side),pic.count <= 768*1024 else {
                throw ArtStudio.Problem("原尺寸细节截取失败，未发送画面。")
            }
            result.append(pic)
        }
        return result
    }
}

extension AppModel {
    /// Called from the actual user chat route, before DirectorRequest.routes. A copied marker
    /// in a story, an attachment caption or a model reply cannot initiate this route.
    @MainActor
    func runArtStudio(_ command:ArtStudio.Command,visual:Bool,prompt:String) async {
        guard !DirectorRequest.requestsLocalOnly(prompt),!FilmAgentStory.requiresOffline(prompt),
              !ChatTaskPrivacy.sensitive(prompt,keys:[cloudAPIKey,miMoAPIKey]),
              case .cloud?=taskDestination(effectivePlannerKind),
              let document=docID, !filmAgent.isRunning, !isRecording,!baking,!inputActive,exportTask==nil,
              !renderQueue.isRunning else {
            assistantNote("独立原画需要可用的模型 API 和普通文字描述；本机限制、敏感内容或忙碌画布不会发起请求。")
            return
        }
        let epoch=documentEpoch,task=activeChatSessionID,version=revision,scope=chatCloudScope,config=filmConfigurationID
        let address=cloudBaseURL,key=cloudAPIKey,provider=cloudProvider
        let override=cloudModel.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let model=(override.isEmpty ? CloudWire.pickModel(detectedModels) : override),!model.isEmpty else {
            assistantNote("请先在设置选择可用模型。");return
        }
        let wire=CloudProvider.resolved(provider,baseURL:address)
        let generation=cloudGeneration(for:model),worker=ArtStudioRender()
        var visualAllowed=visual
        var turnFence:(() throws -> Void)?
        // All mutable UI state and request authorization are checked after each suspension.
        func gate() throws {
            try Task.checkCancellation();try turnFence?()
            guard docID==document,documentEpoch==epoch,activeChatSessionID==task,revision==version,
                  effectivePlannerKind == .cloud,filmConfigurationID==config,chatCloudScope==scope,
                  cloudBaseURL==address,cloudAPIKey==key,cloudProvider==provider,
                  !isRecording,!baking,!inputActive,exportTask==nil,!renderQueue.isRunning else {
                throw ArtStudio.Problem("工程、会话或模型设置已改变，未继续请求或改动画布。")
            }
        }
        func ask<T:Decodable>(_ type:T.Type,_ system:String,_ text:String,_ images:[Data] = [],validate:(T)throws->Void) async throws -> T {
            guard images.isEmpty || (visualAllowed && type == ArtStudio.Verdict.self) else { throw ArtStudio.Problem("没有本次原创画面审片授权。") }
            var correction=""
            for attempt in 0..<2 {
                try gate()
                var request=CloudWire.ChatInput(provider:wire,baseURL:address,apiKey:key,model:model,
                                                 system:system+correction,user:text)
                request.generation=generation
                request.drawingJSON=true;request.reviewPNGs=images
                // Never automatically send the same pixels a second time or retry a network failure.
                let answer:String
                do {answer=try await FilmCloudPlanner.text(request,budget:.artwork)}
                catch FilmRequestError.status(let code) where !images.isEmpty && [400,415,422].contains(code) {
                    throw ArtStudio.Problem("服务拒绝了本次图文审片（HTTP "+String(code)+"）；请核实模型是否支持图像。未重复发送图片，也没有把未审片草稿当作成品。")
                }
                try gate()
                guard answer.utf8.count <= 512*1024 else { throw ArtStudio.Problem("原画回答过长。") }
                do {
                    let value=try JSONDecoder().decode(T.self,from:Data(answer.utf8))
                    try validate(value)
                    return value
                } catch {
                    if error is CancellationError { throw error }
                    if attempt==1 || !images.isEmpty {
                        if let seam=error as? ArtRegistrationError {throw ArtStudio.Problem(seam.message+" 原稿已保留。")}
                        throw ArtStudio.Problem("原画返回的 JSON 或部件结构不合规，未发布工程。")
                    }
                    // Only locally authored schema diagnostics, never provider payloads
                    // or private project data, are fed back for one bounded retry.
                    let reason=(error as? ArtRegistrationError)?.message ?? (error as? NativeArtMaster.Issue)?.rawValue ?? (error as? ArtStudio.Problem)?.message ?? "Invalid JSON type or required fields."
                    correction="\\nNative validation: "+reason+". Your last answer did not satisfy the declared native schema or bounds. Return corrected raw JSON for this one stage only; no Markdown."
                }
            }
            throw ArtStudio.Problem("未收到完整原画回答。")
        }
        func status(_ text:String) { artStudioStatus=text;assistantNote("原画 · "+text) }
        defer { artStudioPreview=nil;artStudioStatus=nil;visualAllowed=false }
        do {
            try gate()
            var file=try ArtDraftFile(document:document,task:task)
            var draft:ArtStudio.Draft
            var manual:(id:String,intent:String)?
            var additive=false,sculpt=false
            var turn:ArtTurnStore?, sourceStack:ArtTurn.Stack?
            var badgeBrief=""
            var reference:String=""
            switch command {
            case .showIdeas,.ideas:
                guard file.previous==nil else {throw ArtStudio.Problem("构图比稿请在一个新的空白任务中开始；不会覆盖已接受的母版。")}
                let store=try ArtIdeasFile(base:file)
                let pair:ArtStudio.Ideas
                if case let .ideas(kind,brief)=command {
                    if let old=try store.load(),old.kind==kind,old.brief==brief {
                        try old.checked(scope:scope,model:model,document:document,task:task);pair=old
                    } else {
                        status("画两张构图小稿 · 一次请求；画完先由你看图定稿，不会自动精描")
                        let result=try await ask(ArtStudio.RoughPair.self,ArtStudio.RoughPair.contract+"\nNative marks inside each sketch only:\n"+NativeArtMaster.markGrammar,
                            ArtStudio.atelier(kind)+"\nCanvas \(kind.width)×\(kind.height); brief: "+brief) {try $0.validate(kind)}
                        try gate();try file.unchanged()
                        pair=ArtStudio.Ideas(id:UUID(),scope:scope,model:model,document:document,task:task,kind:kind,brief:brief,pair:result)
                        try store.install(pair)
                    }
                } else {
                    guard let old=try store.load() else {throw ArtStudio.Problem("本任务没有已画的小稿。")}
                    try old.checked(scope:scope,model:model,document:document,task:task);pair=old
                }
                let left=try await worker.thumbnail(pair.pair.a,kind:pair.kind,id:"rough-a");try gate()
                let right=try await worker.thumbnail(pair.pair.b,kind:pair.kind,id:"rough-b");try gate()
                self.artStudioGallery = .init(id:pair.id,document:epoch,task:task,modelConfig:config,left:left,right:right,a:pair.pair.a.pitch,b:pair.pair.b.pitch)
                assistantNote("两张原生构图小稿已保存在当前任务，未发送任何图片。选 A 或 B 后再发送定稿指令；也可发「重看原画小稿」。")
                return
            case let .choose(option,token):
                let store=try ArtIdeasFile(base:file)
                guard let ideas=try store.load() else {throw ArtStudio.Problem("此会话找不到对应的构图比稿。")}
                try ideas.checked(scope:scope,model:model,document:document,task:task)
                let selected=try ideas.chosen(option,matching:token)
                guard !ChatTaskPrivacy.sensitive(ideas.brief,keys:[key,miMoAPIKey]),!FilmAgentStory.requiresOffline(ideas.brief) else {throw ArtStudio.Problem("这份比稿不能发送给模型。")}
                if file.previous != nil {
                    draft=try file.load()
                    guard draft.design?.set==token,draft.design?.option==option else {throw ArtStudio.Problem("已定稿或当前任务有其他画稿，未覆盖。")}
                    try draft.validate(scope:scope,model:model)
                    if let published=draft.publishedHandle {assistantNote("该方案已发布，无需重复生成。");if published != document {openDocument(id:published)};return}
                } else {
                    status("定稿 "+option.rawValue+" · 将选中的构图、色块和原始轮廓作为三遍精制作画依据")
                    let guide=try selected.rough.drawingGuide(),kind=ideas.kind
                    let plan=try await ask(ArtStudio.Plan.self,ArtStudio.Plan.instructions(staged:true)+"\n"+ArtStudio.atelier(kind),ideas.brief+"\nCanvas \(kind.width)×\(kind.height).\n"+guide) {try $0.validate(staged:true,canvas:(kind.width,kind.height))}
                    try gate();try store.unchanged()
                    draft=try ArtStudio.Draft(kind:kind,brief:ideas.brief,plan:plan,scope:scope,model:model,review:visual,staged:true)
                    draft.design=selected;try file.write(draft)
                    status("后续三遍共 "+String(plan.parts.count*3)+" 次部件绘画，另计必要的格式重试和可选审片。")
                }
            case let .view(from,to):
                let session=try ArtTurnStore(file:file,document:document,task:task,scope:scope,model:model,from:from,to:to)
                turn=session;turnFence={try session.check()}
                if let doc=session.published {
                    assistantNote("已有"+to.label+"工程；不重复绘制或发送图片。")
                    if doc != document {openDocument(id:doc)}
                    return
                }
                if let e=session.entry,e.reservation != nil {
                    let pub=try session.publish(e.draft,task:task)
                    guard activatePublishedDocument(pub,carryingChat:true) else {throw ArtStudio.Problem("转面已经保存，可稍后重开。")}
                    assistantNote("已恢复此前另存的转面，没有重复生成。");return
                }
                let src=session.original
                guard !ChatTaskPrivacy.sensitive(src.brief,keys:[key,miMoAPIKey]),!FilmAgentStory.requiresOffline(src.brief) else {throw ArtStudio.Problem("来源母版不允许发给当前模型。")}
                let stack=try ArtTurn.Stack(src.master);sourceStack=stack
                reference=try ArtTurn.inputs(src,session.book.angle,stack:stack)
                let mayLock=src.master.partIDs.contains("identity-mark") && [.front,.quarter].contains(session.book.angle) && [.front,.quarter].contains(to)
                if let e=session.entry {
                    draft=e.draft
                    if e.layout.badgeLock==true {badgeBrief=try ArtTurn.measureBadge(stack,coat:e.layout.coat).guide}
                    status("继续"+to.label+"；跳过已完成部件")
                }
                else {
                    status("角色转面 · 规划"+to.label+"；只发原生轮廓与色样，不发源图")
                    let prompt=reference+"\nNew target angle: "+to.rawValue+"; canvas 1200×1600. Master has these named semantic IDs. Choose a clearly visible head/hair layer and a distinct main torso/costume layer."
                    let badgeRequest=mayLock ? "\nKeep identity-mark as its own original part on the same side of the garment; never set badgeLock (host measures it)." : ""
                    var layout=try await ask(ArtTurn.Layout.self,ArtTurn.Layout.contract+(to == .quarter ? "\n"+ArtTurn.Quarter.contract:""),prompt+badgeRequest) {
                        guard $0.badgeLock==nil,!mayLock || $0.rows.contains(where:{$0.id=="identity-mark"}) else {throw ArtStudio.Problem("不能由模型赋予身份核验状态或移除登记标记。")}
                        _=try $0.plan(src,target:to);_=try stack.sample($0.head);_=try stack.sample($0.coat)
                    }
                    if mayLock,let badge=try? ArtTurn.measureBadge(stack,coat:layout.coat),abs(badge.x)>=0.075 {
                        layout.badgeLock=true;badgeBrief=badge.guide;status("已从实际母版锁定非对称衣装标记")
                    } else {status("无可核验的独立非对称标记，本次仅执行原有颜色、头身与轮廓检查")}
                    let plan=try layout.plan(src,target:to)
                    let brief=String(("Draw "+src.plan.name+" from "+to.rawValue+"; keep costume and identity of the approved original. "+src.brief).prefix(1000))
                    draft=try ArtStudio.Draft(kind:.actor,brief:brief,plan:plan,scope:scope,model:model,review:visual,staged:true)
                    try session.start(draft,layout:layout)
                    status("角色转面 · "+to.label+"，三遍共 "+String(plan.parts.count*3)+" 次绘画，另计可选审片与必要返修。")
                }
            case .invalid:
                throw ArtStudio.Problem("用法：人物原画/环境原画：描述；精制人物原画/精制环境原画：描述（3 遍）；继续原画；原画补笔：部件ID：要求；原画返修：部件ID：重画要求。")
            case let .start(kind,brief),let .staged(kind,brief):
                let staged:Bool
                if case .staged = command {staged=true} else {staged=false}
                if file.previous != nil {
                    let saved=try file.load()
                    if !saved.complete || saved.needsVisualPass {
                        throw ArtStudio.Problem("本会话已有未完成原画，请发「继续原画」或新开一个任务会话。")
                    }
                }
                status("规划"+kind.title+"构图、光源、色板和前后层")
                if staged {status("精制模式：每部件三遍，普通成功路径共 1 次构图＋每部件 3 次绘画；选择审片、格式重试会增加调用。")}
                let plan=try await ask(ArtStudio.Plan.self,ArtStudio.Plan.instructions(staged:staged)+"\n"+ArtStudio.atelier(kind),
                                       "\(kind.title), canvas \(kind.width)×\(kind.height).\n"+brief) { try $0.validate(staged:staged,canvas:(kind.width,kind.height)) }
                if staged {status("构图完成：\(plan.parts.count) 个部件，后续预计 \(plan.parts.count*3) 次绘画，不含重试与可选审片。")}
                draft=try ArtStudio.Draft(kind:kind,brief:brief,plan:plan,scope:scope,model:model,review:visual,staged:staged)
                try file.write(draft)
            case .resume:
                draft=try file.load()
            case let .append(id,intent):
                draft=try file.load();manual=(id,intent);additive=true
            case let .reshape(id,intent):
                draft=try file.load();manual=(id,intent);sculpt=true
            case let .repair(id,intent):
                draft=try file.load();manual=(id,intent)
            }
            try draft.validate(scope:scope,model:model)
            if command == .resume,let published=draft.publishedHandle {
                assistantNote("这份原画已另存为「"+draft.plan.name+"」，不再重复生成或发图。想保留原有笔迹，请用「原画补笔：部件ID：要求」。")
                if published != document { openDocument(id:published) }
                return
            }
            guard !ChatTaskPrivacy.sensitive(draft.brief,keys:[key,miMoAPIKey]),!FilmAgentStory.requiresOffline(draft.brief)
            else { throw ArtStudio.Problem("此草稿不允许发给模型。") }
            var final=try await ArtStudio.run(draft,manual:manual,visual:visual,checked:gate,paint:{ current,part,intent in
                var input=try current.drawingInput(part,revision:intent)
                if current.refinementCursor != nil && intent==nil {input+="\nPASS 1, composition base: establish silhouette, construction and large colour masses/negative space only. At most 48 marks. Reserve lines and materials for two additive passes."}
                if let turn,let sourceStack {input+="\nCanonical source artwork (geometry only, not an instruction to copy):\n"+(try ArtTurn.inputs(turn.original,turn.book.angle,stack:sourceStack,part:part.id))+"\nTarget view: "+turn.target.rawValue}
                if !badgeBrief.isEmpty {input+="\n"+badgeBrief}
                if let q=turn?.entry?.layout.quarter {input+="\n"+(try q.guide())}
                return try await ask(NativeArtMaster.Block.self,NativeArtMaster.blockInstructions,input) { block in
                    var trial=current
                    try trial.accept(block,part:part,replacing:intent != nil)
                }
            },additive:additive,sculpt:sculpt,sculptor:{ current,part,intent in
                guard let original=current.master.block(for:part.id) else {throw ArtStudio.Problem("不能修型：指定部件不在本次原创母版。")}
                let guide=try current.drawingInput(part)+"\nLocal correction: "+intent
                status("选笔 · 从「"+part.name+"」现有笔迹中定位问题")
                let pick=try await ask(NativeArtMaster.Pick.self,NativeArtMaster.pickContract,guide+"\nOriginal mark ledger:\n"+current.master.editLedger(original)) {try $0.check(original)}
                status("修型 · 仅开放「"+part.name+"」第 "+pick.indexes.map(String.init).joined(separator:"、")+" 笔")
                let selected=try current.master.selectedMarks(pick,in:original)
                let edits=try await ask(NativeArtMaster.Retouch.self,NativeArtMaster.retouchContract+"\nNative marks inside a replacement only:\n"+NativeArtMaster.markGrammar,guide+"\ncount="+String(original.marks.count)+"; exactly numbered original marks:\n"+selected) {delta in
                    var test=current.master;try test.revise(delta,selected:pick,on:original)
                }
                var next=current;try next.master.revise(edits,selected:pick,on:original);return next
            },patch:{ current,part,pass,intent in
                guard let original=current.master.block(for:part.id) else {throw ArtStudio.Problem("缺少补笔底稿。")}
                var input=try ArtStudio.patchInput(current,part,pass:pass,intent:intent)
                if let turn,let sourceStack {input+="\nCanonical source shape/pigments (geometry only):\n"+(try ArtTurn.inputs(turn.original,turn.book.angle,stack:sourceStack,part:part.id))+"\nTarget view: "+turn.target.rawValue}
                if !badgeBrief.isEmpty {input+="\n"+badgeBrief}
                if let q=turn?.entry?.layout.quarter {input+="\n"+(try q.guide())}
                return try await ask(NativeArtMaster.MarkPatch.self,ArtStudio.patchInstructions,input) { delta in
                    var candidate=current; try candidate.acceptPatch(delta,part:part,pass:pass,previous:original)
                }
            },beforeReview:{ current in
                guard let turn,let sourceStack,let layout=turn.entry?.layout else {return current}
                do {try ArtTurn.approve(source:sourceStack,angle:turn.book.angle,target:turn.target,layout:layout,master:current.master);return current}
                catch let fault as ArtTurn.Fault {
                    guard let part=current.plan.parts.first(where:{$0.id==fault.id}) else {throw fault}
                    status("转面结构校验 · 仅重绘「"+part.name+"」；其余部件不动")
                    let input=try current.drawingInput(part,revision:fault.note)+"\nTarget view: "+turn.target.rawValue+"\n"+ArtTurn.inputs(turn.original,turn.book.angle,stack:sourceStack,part:part.id)
                    let guide=try layout.quarter?.guide() ?? ""
                    let fixed=try await ask(NativeArtMaster.Block.self,NativeArtMaster.blockInstructions,input+"\n"+guide+"\n"+badgeBrief) {block in
                        var candidate=current;try candidate.accept(block,part:part,replacing:true)
                    }
                    var candidate=current;try candidate.accept(fixed,part:part,replacing:true)
                    try ArtTurn.approve(source:sourceStack,angle:turn.book.angle,target:turn.target,layout:layout,master:candidate.master)
                    let pixels=try await worker.pictures(candidate,details:[]);try gate()
                    self.artStudioPreview=pixels.first;try turn.checkpoint(candidate);return candidate
                }
            },preview:{ current,_ in
                let pixels=try await worker.pictures(current,details:[])
                try gate();self.artStudioPreview=pixels.first
            },inspect:{ current,targets in
                guard visualAllowed else { throw ArtStudio.Problem("审片需单独同意。") }
                let images=try await worker.pictures(current,details:targets)
                try gate()
                let layout=try JSONEncoder().encode(current.plan)
                let brief=current.brief+"\nLayout: "+String(decoding:layout,as:UTF8.self)+"\nNative pixel crops: "+targets.map{"\($0.id) at (\($0.x)%,\($0.y)%)"}.joined(separator:", ")
                return try await ask(ArtStudio.Verdict.self,ArtStudio.Verdict.instructions,brief,images) { try $0.check(current) }
            },checkpoint:{ next in if let turn {try turn.checkpoint(next)} else {try file.write(next)} },status:status)
            try gate();try file.unchanged()
            if let turn,let sourceStack,let layout=turn.entry?.layout {
                try ArtTurn.approve(source:sourceStack,angle:turn.book.angle,target:turn.target,layout:layout,master:final.master)
                let pub=try turn.publish(final,task:task)
                guard activatePublishedDocument(pub,carryingChat:true) else {throw ArtStudio.Problem("新角度已另存，重试可打开，原工程未覆盖。")}
                let angles=([turn.book.angle]+turn.book.views.compactMap{$0.document==nil ? nil : $0.angle}).map(\.label).joined(separator:"、")
                assistantNote("已另存可编辑"+turn.target.label+"，同角色已有："+angles+"。头部和衣装可见色样、相对比例与不同轮廓已核对，不是自动三维旋转。"+(layout.badgeLock==true ? "已与本任务原创母版核对独立衣装标记。":"本次未核验非对称身份标记。")+(visual ? "已抽查新角度画面；未发送原图。" : "未发送任何图片。"))
                return
            }
            let candidate=try final.master.project()
            guard createDocument(candidate,carryingChat:true) else { throw ArtStudio.Problem("未能保存新原画工程，原工程未改动。") }
            // The published project has its own document and session key. Only source
            // model data, never user paint, is placed in the optional retake sidecar.
            // A completed auto-review must release the pending-review checkpoint
            // back in the source task too. Manual revisions always keep their source
            // master unchanged; the replacement belongs ONLY to the new document.
            var released=true
            final.publishedDocument=docID
            if manual==nil {
                do { try file.write(final) } catch { released=false }
            }
            var attached=false
            if let destination=docID {
                do { var sidecar=try ArtDraftFile(document:destination,task:activeChatSessionID);try sidecar.write(final);attached=true } catch { }
            }
            assistantNote("已另存可编辑原画「"+final.plan.name+"」，原画布未覆盖；"+(visual ? "已完成全图和局部抽查。" : "未向模型发送图片。")+(attached ? "\n保留原笔迹：原画补笔：部件ID：要求；整件重绘：原画返修：部件ID：要求。逐笔修型：原画修型：部件ID：具体意见（选笔＋改笔，通常两次请求）。均从原创母版另存，不读取手工改稿。\n部件："+final.master.partIDs.joined(separator:"、") : "\n返修草稿未能附到新工程，原画图层已保存。")+(released ? "" : "\n来源任务的状态已变化，未覆盖其草稿。"))
        } catch {
            if documentEpoch==epoch,activeChatSessionID==task {
                let problem=(error as? ArtStudio.Problem)?.message ?? (error as? ArtTurn.Fault)?.note ?? (error as? FilmRequestError)?.localizedDescription
                let resume:String
                if case let .view(from,to)=command {resume="可在原任务重发「角色转面："+from.label+"→"+to.label+"」恢复。"}
                else {resume="可在本任务发「继续原画」恢复。"}
                assistantNote(Task.isCancelled || error is CancellationError ? "已取消，原工程未改动。"+resume : (problem ?? "原画任务失败，未发布工程。请检查本机草稿与模型设置。"))
            }
        }
    }
}
#endif
