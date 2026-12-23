#if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
import Foundation

/// Deliberately separate from project/AI history. No provider configuration, attachments, editor
/// contents, prior versions or prompts enter an asset. The index holds labels, not artwork.
@MainActor enum StudioMotionShelf {
    typealias Asset=StudioMotionAsset
    static let limit=8*1024*1024
    private static func folder()throws->URL {
        guard let home=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first else {throw Asset.Fault.source}
        var d=home.appendingPathComponent("ArtMotionAssets-v1",isDirectory:true)
        try FileManager.default.createDirectory(at:d,withIntermediateDirectories:true)
        var flags=URLResourceValues();flags.isExcludedFromBackup=true;try d.setResourceValues(flags);return d
    }
    private static func data(_ url:URL,max:Int)throws->Data {
        let a=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey])
        guard a.isRegularFile==true,a.isSymbolicLink != true,let n=a.fileSize,n>0,n<=max else {throw Asset.Fault.source}
        let bytes=try Data(contentsOf:url);guard bytes.count==n else {throw Asset.Fault.conflict};return bytes
    }
    static func rows()throws->[Asset.Header] {
        let u=try folder().appendingPathComponent("index.json")
        guard FileManager.default.fileExists(atPath:u.path) else {return []}
        let r=try JSONDecoder().decode([Asset.Header].self,from:data(u,max:128*1024))
        guard r.count<=32,Set(r.map(\.id)).count==r.count else {throw Asset.Fault.conflict};return r
    }
    private static func saveRows(_ list:[Asset.Header],dir:URL)throws {
        try JSONEncoder().encode(list).write(to:dir.appendingPathComponent("index.json"),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
    static func read(_ id:UUID)throws->(Asset,Int) {
        guard let h=try rows().first(where:{$0.id==id}) else {throw Asset.Fault.source}
        let bytes=try data(folder().appendingPathComponent(id.uuidString+".json"),max:limit)
        let a=try JSONDecoder().decode(Asset.self,from:bytes)
        guard a.header==h,a.project.layer(a.root)?.tags.contains(Asset.tag)==true else {throw Asset.Fault.conflict}
        try ProjectFile.validate(a.project);return (a,bytes.count)
    }
    static func remove(_ id:UUID)throws {
        let d=try folder(),r=try rows()
        guard r.contains(where:{$0.id==id}) else {throw Asset.Fault.source}
        try saveRows(r.filter{$0.id != id},dir:d)
        try FileManager.default.removeItem(at:d.appendingPathComponent(id.uuidString+".json"))
    }
    static func register(document:String,task:UUID)throws->Asset.Header {
        var index=try rows()
        if let prior=index.first(where:{$0.document==document && $0.task==task}) {return try read(prior.id).0.header}
        guard index.count<32 else {throw ArtStudio.Problem("原画资产架已满（32 份），请先移除不再需要的登记副本。")}
        let side=try ArtDraftFile(document:document,task:task)
        let p:Project,role:Asset.Role,origin:UUID
        var semantic=[UUID:String]()
        if side.previous != nil,let d=try? side.load(),d.publishedHandle==document {
            try d.validate(scope:d.scope,model:d.model);p=try d.master.project()
            role=d.kind == .actor ? .actor:.background
            for layer in p.layers {
                if let tag=layer.tags.first(where:{$0.hasPrefix("art-part:")}) {semantic[layer.id]=String(tag.dropFirst(9))}
            }
            guard Set(semantic.values)==Set(d.master.partIDs),semantic.count==d.master.partIDs.count,
                  let first=d.master.partIDs.first,let id=semantic.first(where:{$0.value==first})?.key else {throw Asset.Fault.source}
            origin=id // retained across the original native master's single-part retake
            try side.unchanged()
        } else {
            let svg=try SVGArtworkFile(side.url.deletingPathExtension().appendingPathExtension("svg-master.json"))
            let out=try svg.export(document:document,task:task)
            guard out.document==document else {throw Asset.Fault.source}
            p=try out.master.project();role=out.master.plan.format == .portrait ? .actor:.background;origin=out.master.id
            for l in p.layers {
                if let key=l.tags.first(where:{$0.hasPrefix("art-svg-group:")}) {semantic[l.id]=String(key.dropFirst("art-svg-group:".count))}
            }
            guard Set(semantic.values)==Set(out.master.groups.map(\.id)) else {throw Asset.Fault.loss};try svg.check()
        }
        let h=Asset.Header(id:UUID(),origin:origin,role:role,title:p.name,document:document,task:task)
        let asset=try Asset.build(p,header:h,semantic:semantic),bytes=try JSONEncoder().encode(asset)
        guard bytes.count<=limit else {throw ArtStudio.Problem("登记副本超过 8 MiB；原稿未改。")}
        let d=try folder(),fm=FileManager.default
        let saved=try fm.contentsOfDirectory(at:d,includingPropertiesForKeys:[.fileSizeKey])
        var size=0
        for u in saved {size+=try u.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0}
        guard size+bytes.count<=64*1024*1024 else {throw ArtStudio.Problem("本机资产架总量超过 64 MiB，请先移除不用的版本。")}
        let url=d.appendingPathComponent(h.id.uuidString+".json")
        try bytes.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        do {index.append(h);try saveRows(index,dir:d)} catch {try? fm.removeItem(at:url);throw error}
        return h
    }
}
#endif
