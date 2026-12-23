import Foundation

extension FreeSVGStudio {
    struct Context:Codable,Equatable {let scope:UUID,model:String,document:String,task:UUID}
    struct Product:Codable {let document:String,master:Master}
    struct Repair:Codable,Equatable {let id:String,note:String}
    struct Job:Codable {
        var master:Master
        let userEdit:Repair?
        var pending:Repair?=nil
        var requiresReview:Bool,reviewed=false,round=0
        var blocked:String?=nil,reserve:DocumentLibrary.Publication?=nil
        // Only recipe jobs need to bind deterministic export bytes to a reserved native snapshot.
        var reservedDetailSVG:Data?=nil
    }
    struct Receipt:Codable {let edit:Repair?,document:String}
    struct Record:Codable {
        let context:Context
        var approved:Product?=nil,job:Job?=nil,last:Receipt?=nil
    }
    struct Verdict:Codable {
        let ready:Bool,group:String?,observed:String?
        func validate(_ m:Master,only:String?)throws {
            if ready {guard group==nil,observed==nil else {throw Problem("审片状态冲突。")};return}
            guard let group,let observed,m.groups.contains(where:{$0.id==group}),only==nil || group==only,
                  clean(observed,bytes:1000) else {throw Problem("请指出画面中一个具体可见的问题及所属的允许组。")}
        }
        static let contract="""
        Inspect only the provided pixels of the model-authored static artwork. Compare the visible framing, silhouette/gesture, material separation, spatial support, light sources and focal hierarchy to the brief; transparency in an isolated group is intentional. If satisfactory return {"ready":true}. Otherwise name ONE allowed semantic group and describe a concrete observed defect/location and the corrective art change in {"ready":false,"group":"id","observed":"..."}; no prose, file references or unrelated requests.
        """
    }
    /// Pure state transitions plus injected native render/model/storage. Full XML never touches a web view.
    @MainActor static func draw(_ initial:Job,visual:Bool,gate:()throws->Void,
        generate:(Master,Part,String?)async throws->Group,
        preview:(Project)async throws->Void,
        inspect:(Master,String?)async throws->Verdict,
        checkpoint:(Job)throws->Void,status:(String)->Void)async throws->Job {
        var job=initial
        func check()throws {try Task.checkCancellation();try gate()}
        try check()
        guard job.reserve==nil,job.blocked==nil else {throw Problem(job.blocked ?? "已进入另存阶段，不能重新绘制。")}
        if job.requiresReview && !job.reviewed && !visual {throw Problem("该任务要求看图复检。请在本次点击审片授权后继续，不会自动发送已存图片。")}
        if visual && !job.requiresReview {job.requiresReview=true;try checkpoint(job)}
        func piece(_ id:String,_ intent:String?)async throws {
            guard let part=job.master.plan.groups.first(where:{$0.id==id}) else {throw Problem("指定分组不存在。")}
            try check();let result=try await generate(job.master,part,intent);try check()
            var next=job
            let effective=intent.flatMap{_ in job.master.groups.first(where:{$0.id==id})}.map{result.overlay(on:$0)} ?? result
            if !effective.detailIDs.isEmpty {
                let targets=Set(try effective.bindings().map(\.target))
                let clipped=targets.isEmpty ? "" : " · 按 "+String(targets.count)+" 个轮廓裁切并保留前景遮挡"
                status("本机展开 "+String(effective.detailIDs.count)+" 条矢量细节"+clipped+" · "+id)
            }
            try next.master.accept(result,as:id,replacing:intent != nil)
            // Native project has already been validated, so checkpoint even if rendering is interrupted.
            if intent != nil {next.pending=nil};next.reviewed=false
            try checkpoint(next);job=next;try await preview(job.master.project());try check()
        }
        if let fix=job.pending {status("局部修订 · "+fix.id);try await piece(fix.id,fix.note)}
        while !job.master.complete {
            let i=job.master.groups.count,p=job.master.plan.groups[i];status("绘制 \(i+1)/\(job.master.plan.groups.count) · "+p.id)
            try await piece(p.id,nil)
        }
        if job.requiresReview && !job.reviewed {
            guard visual else {throw Problem("本轮没有图片授权。")}
            // On a retake, never upload the old/unchanged illustration: only the NEWLY redrawn group.
            let target=job.userEdit?.id
            status(target==nil ? "审片 · 本次新画的完整母版":"审片 · 只发新绘的单组")
            var verdict=try await inspect(job.master,target);try check();try verdict.validate(job.master,only:target)
            if !verdict.ready,job.round==0,let id=verdict.group,let note=verdict.observed {
                job.round=1;job.pending=Repair(id:id,note:note);try checkpoint(job)
                status("视觉修稿 · 只改 "+id);try await piece(id,note)
                status("复检 · "+(target ?? "新作整图"))
                verdict=try await inspect(job.master,target);try check();try verdict.validate(job.master,only:target)
            }
            guard verdict.ready else {
                job.blocked="仍未通过复检："+(verdict.observed ?? "画面未获通过")+"。可发「SVG修稿：组ID：具体要求」继续，未发布。"
                try checkpoint(job);throw Problem(job.blocked!)
            }
            job.reviewed=true;try checkpoint(job)
        }
        // A previous interruption could occur after checkpointing the last group but before preview.
        try await preview(job.master.project());try check();return job
    }
}

@MainActor final class SVGArtworkFile {
    typealias Studio=FreeSVGStudio
    let url:URL
    private var previous:Data?
    init(_ url:URL)throws {self.url=url;previous=try Self.bytes(url)}
    static func bytes(_ url:URL)throws->Data? {
        guard FileManager.default.fileExists(atPath:url.path) else {return nil}
        let r=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard r.isRegularFile==true,r.isSymbolicLink != true,let n=r.fileSize,(1...4*1024*1024).contains(n) else {throw Studio.Problem("原画记录类型或大小不受支持。")}
        let data=try Data(contentsOf:url);guard data.count<=4*1024*1024 else {throw Studio.Problem("母版记录过大。")};return data
    }
    var sourceURL:URL {url.deletingPathExtension().appendingPathExtension("svg")}
    private func pin(_ master:Studio.Master)throws {
        let data=Data(try master.source().utf8)
        if let old=try Self.bytes(sourceURL) {
            guard old==data else {throw Studio.Problem("源 SVG 文件与交付母版不符，已拒绝覆盖。")}
        } else {try data.write(to:sourceURL,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])}
    }
    func check()throws {guard try Self.bytes(url)==previous else {throw Studio.Problem("另一个窗口已更新 SVG 原稿，未覆盖。")}}
    func read(_ ctx:Studio.Context)throws->Studio.Record {
        guard let previous else {return .init(context:ctx)}
        let r=try JSONDecoder().decode(Studio.Record.self,from:previous)
        guard r.context==ctx else {throw Studio.Problem("原稿不属于当前任务或模型配置。")}
        try r.approved?.master.checked();try r.job?.master.checked();return r
    }
    /// Export requires ownership of the local document/task, not a still-valid network subscription.
    func export(document:String,task:UUID)throws->Studio.Product {
        guard let previous,let r=try? JSONDecoder().decode(Studio.Record.self,from:previous),r.context.document==document,r.context.task==task,
              let product=r.approved,product.master.complete else {throw Studio.Problem("当前任务还没有已发布的 SVG 母版。")}
        _=try product.master.project()
        guard try Self.bytes(sourceURL)==Data(product.master.source().utf8) else {throw Studio.Problem("原始 SVG 文件与草稿记录不一致，未导出。")};return product
    }
    func save(_ r:Studio.Record)throws {
        try check();let bytes=try JSONEncoder().encode(r)
        guard bytes.count<=4*1024*1024 else {throw Studio.Problem("本机 SVG 原稿记录超限，原件未动。")}
        try bytes.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);previous=bytes
    }
    /// Stage native bytes exactly once. Reconstructing an imported SVG intentionally creates fresh layer UUIDs.
    /// Therefore cold recovery uses DocumentLibrary's reserved byte receipt, not a second import as a substitute.
    func publish(_ job:Studio.Job,record:inout Studio.Record,library:DocumentLibrary,
                 destination:(String)throws->SVGArtworkFile)throws->DocumentLibrary.PublishedDocument {
        guard job.master.complete,job.pending==nil,job.blocked==nil,(!job.requiresReview || job.reviewed) else {throw Studio.Problem("原画尚未完成或尚未通过要求的复检。")}
        try check();var ready=job
        let hasDetails=ready.master.groups.contains(where:{!$0.detailIDs.isEmpty})
        let sourceReceipt=(hasDetails || ready.reservedDetailSVG != nil) ? Data(try ready.master.source().utf8):nil
        if ready.reserve==nil {
            ready.reserve=try library.stagePublication(ready.master.project());ready.reservedDetailSVG=sourceReceipt
            record.job=ready;try save(record)
        } else if sourceReceipt != ready.reservedDetailSVG {
            throw Studio.Problem("已预留的原生工程与这次本机细节展开不一致，未发布或覆盖文件。")
        }
        guard let reserve=ready.reserve else {throw Studio.Problem("未能预留独立工程。")}
        let published=try library.publish(reserve),id=published.handle.id,owner=record.context
        let product=Studio.Product(document:id,master:ready.master)
        let side=try destination(id),ctx=Studio.Context(scope:owner.scope,model:owner.model,document:id,task:owner.task)
        var dst=try side.read(ctx);try side.pin(ready.master)
        if let existing=dst.approved {
            guard existing.document==id,existing.master==ready.master else {throw Studio.Problem("目标母版已经变化，未覆盖。")}
        } else {guard dst.job==nil else {throw Studio.Problem("目标任务有未交付的工作。")};dst.approved=product;try side.save(dst)}
        // Revisions of a published drawing never overwrite that drawing's stored source.
        if record.approved==nil {try pin(ready.master);record.approved=product}
        record.last = .init(edit:ready.userEdit,document:id);record.job=nil;try save(record)
        try? library.finishPublication(reserve);return published
    }
}
