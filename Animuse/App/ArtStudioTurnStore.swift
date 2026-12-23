#if (os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST) || ANIMUSE_ART_TURN_HOST
import Foundation

/// Private scratch, not part of user documents, exports, task context or iCloud.
@MainActor
struct ArtDraftFile {
    let url:URL
    private(set) var previous:Data?
    static let limit=8*1024*1024
    static func location(document:String,task:UUID) throws->URL {
        #if ANIMUSE_ART_TURN_HOST
        let support:URL?=ProjectStore.artTestRoot
        #else
        let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first
        #endif
        guard !document.isEmpty,let root=support
        else { throw ArtStudio.Problem("没有可用的本机原画草稿目录。") }
        let key=PortableMedia.fingerprint(Data(document.utf8)).sha256
        var dir=root.appendingPathComponent("ArtStudioDrafts",isDirectory:true).appendingPathComponent(key,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        #if os(iOS)
        var flags=URLResourceValues();flags.isExcludedFromBackup=true;try dir.setResourceValues(flags)
        #endif
        return dir.appendingPathComponent(task.uuidString+".json")
    }
    init(document:String,task:UUID) throws {
        url=try Self.location(document:document,task:task);previous=try Self.read(url)
    }
    init(cameraOf base:ArtDraftFile,right:Bool,angle:ArtStudio.StreetAngle?=nil)throws {
        let suffix=angle.map{"street-oblique-"+$0.rawValue+".json"} ?? (right ? "street-right.json":"street-left.json")
        url=base.url.deletingPathExtension().appendingPathExtension(suffix)
        previous=try Self.read(url)
    }
    // Separate per-camera scratch, never replace the original source or a manual canvas.
    mutating func publishCamera(_ final:ArtStudio.Draft,task:UUID)throws->DocumentLibrary.PublishedDocument {
        guard let origin=final.alternate,origin.task==task,final.plan.street != nil,final.complete,final.study?.blocked==false,!final.needsVisualPass else {throw ArtStudio.Problem("新机位尚未通过复检。")}
        let home=try ArtDraftFile(document:origin.document,task:task),src=try home.load()
        try src.validate(scope:final.scope,model:final.model);try final.validate(scope:final.scope,model:final.model)
        guard let bytes=home.previous,PortableMedia.fingerprint(bytes).sha256==origin.source,src.publishedHandle==origin.document,
              src.alternate==nil,let scene=src.plan.street,src.study?.style==final.study?.style,
              try ArtDraftFile(cameraOf:home,right:origin.right,angle:origin.angle).url==url,
              try scene.moved(right:origin.right,angle:origin.angle,plan:src.plan)==final.plan.street else {throw ArtStudio.Problem("发布机位与源工程、任务或原始空间约定不符。")}
        if previous != nil {let saved=try load();guard saved.alternate==origin,saved.publishedHandle==nil else {throw ArtStudio.Problem("机位已发布或来源变化，未覆盖。")}}
        try write(final)
        let ru=url.appendingPathExtension("reservation"),library=ProjectStore.library
        let reservation:DocumentLibrary.Publication
        if let bytes=try Self.read(ru) {reservation=try JSONDecoder().decode(DocumentLibrary.Publication.self,from:bytes)}
        else {
            reservation=try library.stagePublication(final.master.project())
            try JSONEncoder().encode(reservation).write(to:ru,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        }
        let pub=try library.publish(reservation)
        guard try pub.project.layers==final.master.project().layers else {throw ArtStudio.Problem("新机位预留的母版不符，未覆盖。")}
        var output=final;output.publishedDocument=pub.handle.id
        var side=try ArtDraftFile(document:pub.handle.id,task:task)
        if side.previous==nil {try side.write(output)}
        else {let saved=try side.load();guard saved.publishedHandle==pub.handle.id,saved.master==output.master,saved.alternate==output.alternate else {throw ArtStudio.Problem("目标母版已变动，未覆盖。")}}
        try write(output)
        try? library.finishPublication(reservation)
        return pub
    }
    static func read(_ url:URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath:url.path) else { return nil }
        let info=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size <= limit
        else { throw ArtStudio.Problem("原画草稿超过本机容量或已改变，未覆盖。") }
        let value=try Data(contentsOf:url)
        guard value.count <= limit else { throw ArtStudio.Problem("原画草稿过大。") }
        return value
    }
    func unchanged() throws {
        guard try Self.read(url)==previous else { throw ArtStudio.Problem("另一窗口已更新原画草稿，请重新打开后继续。") }
    }
    mutating func write(_ draft:ArtStudio.Draft) throws {
        try unchanged()
        let data=try JSONEncoder().encode(draft)
        guard data.count <= Self.limit else { throw ArtStudio.Problem("原画草稿超过本机存储上限。") }
        try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        previous=data
    }
    func load() throws -> ArtStudio.Draft {
        guard let previous else { throw ArtStudio.Problem("本次对话还没有原画草稿。") }
        return try JSONDecoder().decode(ArtStudio.Draft.self,from:previous)
    }
}


/// Private per-document/task pointers into a turn-sheet family. Only masters generated in
/// the named task are eligible; no imported or editable document is used as a model input.
@MainActor final class ArtTurnStore {
    struct Link:Codable,Equatable {
        let family:UUID, root:String,rootTask:UUID,document:String,task:UUID,angle:ArtTurn.Angle
    }
    struct Entry:Codable {
        let angle:ArtTurn.Angle, layout:ArtTurn.Layout
        var draft:ArtStudio.Draft, reservation:DocumentLibrary.Publication?, document:String?
    }
    struct Book:Codable {
        let version:Int, family:UUID,root:String,rootTask:UUID,angle:ArtTurn.Angle,source:ArtStudio.Draft
        var views:[Entry]
    }
    let url:URL, target:ArtTurn.Angle
    private(set) var book:Book
    private var receipt:Data?
    var original:ArtStudio.Draft {book.source}
    var entry:Entry? {book.views.first{$0.angle==target}}
    var published:String? {target==book.angle ? book.root : entry?.document}
    static func linkURL(_ f:ArtDraftFile)->URL {f.url.deletingPathExtension().appendingPathExtension("view-link.json")}
    static func familyURL(_ f:ArtDraftFile)->URL {f.url.deletingPathExtension().appendingPathExtension("view-family.json")}
    static func bytes(_ url:URL,limit:Int)throws->Data? {
        guard FileManager.default.fileExists(atPath:url.path) else {return nil}
        let a=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey])
        guard a.isSymbolicLink != true,a.isRegularFile==true,let n=a.fileSize,(1...limit).contains(n) else {throw ArtStudio.Problem("转面记录类型或大小不受支持。")}
        let d=try Data(contentsOf:url);guard d.count<=limit else {throw ArtStudio.Problem("转面记录过大。")};return d
    }
    static func installLink(_ link:Link,to url:URL)throws {
        if let data=try bytes(url,limit:8192) {
            guard try JSONDecoder().decode(Link.self,from:data)==link else {throw ArtStudio.Problem("此工程已属于另一原画转面组，未覆盖。")}
        } else {try JSONEncoder().encode(link).write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])}
    }
    init(file:ArtDraftFile,document:String,task:UUID,scope:UUID,model:String,from:ArtTurn.Angle,to:ArtTurn.Angle)throws {
        let active=try file.load()
        try active.validate(scope:scope,model:model)
        guard active.kind == .actor,active.publishedHandle==document,from != to else {throw ArtStudio.Problem("请在已完成的人物原画工程的原任务中转面，声明不同的当前与目标角度；不会读取手工画布。")}
        let pointer=try Self.bytes(Self.linkURL(file),limit:8192).map{try JSONDecoder().decode(Link.self,from:$0)}
        if let p=pointer {guard p.document==document,p.task==task,p.angle==from else {throw ArtStudio.Problem("声明角度与当前原画工程的转面记录不符。")}}
        let home=try ArtDraftFile(document:pointer?.root ?? document,task:pointer?.rootTask ?? task)
        url=Self.familyURL(home);target=to
        receipt=try Self.bytes(url,limit:26*1024*1024)
        if let data=receipt {
            book=try JSONDecoder().decode(Book.self,from:data)
            guard book.version==1,book.root==(pointer?.root ?? document),book.rootTask==(pointer?.rootTask ?? task),
                  book.source.publishedHandle==book.root,book.source.kind == .actor,
                  pointer?.family==nil || pointer?.family==book.family,
                  book.views.count<=3,Set(book.views.map(\.angle)).count==book.views.count,
                  !book.views.contains(where:{$0.angle==book.angle}),
                  (from==book.angle ? document==book.root : book.views.contains(where:{$0.angle==from && $0.document==document})) else {throw ArtStudio.Problem("转面组或源工程记录不匹配，未发送数据。")}
            try book.source.validate(scope:scope,model:model)
        } else {
            guard pointer==nil else {throw ArtStudio.Problem("转面组的来源记录缺失。")}
            book=Book(version:1,family:UUID(),root:document,rootTask:task,angle:from,source:active,views:[])
            try save(book)
        }
        try Self.installLink(Link(family:book.family,root:book.root,rootTask:book.rootTask,document:document,task:task,angle:from),to:Self.linkURL(file))
    }
    func check()throws {
        guard try Self.bytes(url,limit:26*1024*1024)==receipt else {throw ArtStudio.Problem("另一窗口已更新角色转面，请重新打开。")}
    }
    private func save(_ value:Book)throws {
        try check()
        let data=try JSONEncoder().encode(value)
        guard data.count<=26*1024*1024 else {throw ArtStudio.Problem("本地转面组超过容量；原工程保留。")}
        try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);receipt=data;book=value
    }
    func start(_ draft:ArtStudio.Draft,layout:ArtTurn.Layout)throws {
        guard entry==nil,target != book.angle else {throw ArtStudio.Problem("该角度已有草稿。")}
        try admit(draft,layout:layout)
        var next=book;next.views.append(.init(angle:target,layout:layout,draft:draft,reservation:nil,document:nil));try save(next)
    }
    func checkpoint(_ draft:ArtStudio.Draft)throws {
        guard let i=book.views.firstIndex(where:{$0.angle==target}),book.views[i].reservation==nil,book.views[i].document==nil else {throw ArtStudio.Problem("转面交付状态已变化。")}
        try admit(draft,layout:book.views[i].layout)
        var next=book;next.views[i].draft=draft;try save(next)
    }
    private func admit(_ draft:ArtStudio.Draft,layout:ArtTurn.Layout)throws {
        try draft.validate(scope:book.source.scope,model:book.source.model)
        guard draft.kind == .actor,try draft.plan==layout.plan(book.source,target:target),draft.refinementCursor != nil else {throw ArtStudio.Problem("角度草稿和母版登记的身份、目标或分件不一致。")}
    }
    /// A saved reservation can be recovered before or after the first public file write.
    func reserve(_ final:ArtStudio.Draft)throws->DocumentLibrary.Publication {
        guard final.complete,!final.needsVisualPass,let i=book.views.firstIndex(where:{$0.angle==target}),book.views[i].document==nil else {throw ArtStudio.Problem("转面尚未完成或已经发布。")}
        try admit(final,layout:book.views[i].layout);try check()
        if let old=book.views[i].reservation {guard book.views[i].draft.master==final.master else {throw ArtStudio.Problem("交付中的母版已经变化。")};return old}
        let receipt=try ProjectStore.library.stagePublication(final.master.project())
        var next=book;next.views[i].draft=final;next.views[i].reservation=receipt;try save(next);return receipt
    }
    /// Persist the exact document reservation BEFORE publishing. Interrupted publication
    /// reuses it, rather than regenerating/repaying or overwriting a manually edited file.
    func publish(_ final:ArtStudio.Draft,task:UUID)throws->DocumentLibrary.PublishedDocument {
        guard final.complete,!final.needsVisualPass,let i=book.views.firstIndex(where:{$0.angle==target}) else {throw ArtStudio.Problem("转面尚未完成或未复检。")}
        let reserve=try self.reserve(final),library=ProjectStore.library
        let pub=try library.publish(reserve)
        guard try pub.project.layers==final.master.project().layers else {throw ArtStudio.Problem("预留工程与可编辑转面母版不一致。")}
        var delivered=book.views[i].draft;delivered.publishedDocument=pub.handle.id
        var side=try ArtDraftFile(document:pub.handle.id,task:task)
        if side.previous==nil {try side.write(delivered)}
        else {let saved=try side.load();guard saved.publishedHandle==pub.handle.id,saved.master==delivered.master,saved.scope==delivered.scope else {throw ArtStudio.Problem("目标任务母版已经变化，不覆盖。")}}
        try Self.installLink(Link(family:book.family,root:book.root,rootTask:book.rootTask,document:pub.handle.id,task:task,angle:target),to:Self.linkURL(side))
        var next=book;next.views[i].document=pub.handle.id;next.views[i].draft=delivered
        next.views[i].reservation=nil;try save(next)
        try? library.finishPublication(reserve)
        return pub
    }
}
/// Separate protected task scratch. Reading options never interprets an editable user canvas.
@MainActor struct ArtIdeasFile {
    let url:URL,saved:Data?
    init(base:ArtDraftFile)throws {
        url=base.url.deletingPathExtension().appendingPathExtension("ideas.json")
        saved=try ArtTurnStore.bytes(url,limit:128*1024)
    }
    func unchanged()throws {
        guard try ArtTurnStore.bytes(url,limit:128*1024)==saved else {throw ArtStudio.Problem("另一窗口更新了构图比稿，未覆盖。")}
    }
    func load()throws->ArtStudio.Ideas? {try saved.map{try JSONDecoder().decode(ArtStudio.Ideas.self,from:$0)}}
    func install(_ proposal:ArtStudio.Ideas)throws {
        try unchanged();try proposal.checked(scope:proposal.scope,model:proposal.model,document:proposal.document,task:proposal.task);let bytes=try JSONEncoder().encode(proposal)
        guard bytes.count<=128*1024 else {throw ArtStudio.Problem("两张小稿超过本地预算。")}
        try bytes.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
}
#endif
