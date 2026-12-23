import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import ImageIO

/// The system may revoke a Photos URL as soon as the transfer closure
/// returns. Snapshot inside that closure; never use loadTransferable(Data)
/// for a potentially huge movie.
private struct PickedChatAsset: Transferable {
    let item: ChatAttachment
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType:.movie) { value in try read(value.file,movie:true) }
        FileRepresentation(importedContentType:.image) { value in try read(value.file,movie:false) }
    }
    private static func read(_ url: URL, movie: Bool) throws -> Self {
        let kind: ChatAttachment.Kind = movie ? .movie : .photo
        let raw = try PortableMediaFiles.snapshot(url,remaining:kind.budget)
        // Some photo library providers return temporary URLs without a suffix.
        // Supply a decoding hint only; the native decoder still checks content.
        let suffix = (try? ChatAttachment.Kind(suffix:raw.suffix)) == kind ? raw.suffix : (movie ? "mov" : "png")
        let snap = PortableMediaFiles.Snapshot(bytes:raw.bytes,suffix:suffix,stamp:raw.stamp,version:raw.version)
        return Self(item:try ChatAttachment([snap]))
    }
}

struct ChatAttachmentButton: View {
    @EnvironmentObject private var vm: AppModel
    @ObservedObject var draft: ChatAttachmentDraft
    let onOpen: () -> Void
    @State private var artPick=false
    @State private var photos = false
    @State private var files = false
    @State private var selection = [PhotosPickerItem]()
    @State private var epoch: UUID?
    @State private var session: UUID?
    @State private var kind = ""
    @State private var types: [UTType] = [.data]

    var body: some View {
        Menu {
            Button {
                onOpen();epoch=vm.documentEpoch;session=vm.activeChatSessionID;artPick=true
            } label: {Label("本机分层原画",systemImage:"square.3.layers.3d")}
            .accessibilityIdentifier("chat.attach.studio-art")
            Button { choose("photos") } label: { Label("照片或视频",systemImage:"photo.on.rectangle") }
                .accessibilityIdentifier("chat.attach.photos")
            Button { choose("files") } label: { Label("文件、声音或工程",systemImage:"folder") }
                .accessibilityIdentifier("chat.attach.files")
            Button { choose("sequence") } label: { Label("图片序列",systemImage:"square.stack.3d.up") }
                .accessibilityIdentifier("chat.attach.sequence")
        } label: {
            Image(systemName:"plus").font(.body.weight(.semibold))
                .foregroundStyle(Theme.text).frame(width:44,height:44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chat.attach")
        .accessibilityLabel("添加素材")
        .accessibilityHint("照片、视频、声音、图稿或工程，点发送后才会应用")
        .disabled(vm.chatBusy || draft.isBusy || draft.available == 0 || draft.items.first?.opensDocument == true)
        .photosPicker(isPresented:$photos,selection:$selection,maxSelectionCount:max(1,draft.available),
                      selectionBehavior:.ordered,matching:kind == "image" ? .images : .any(of:[.images,.videos]),
                      preferredItemEncoding:.current)
        .sheet(isPresented:$artPick) { StudioArtShelfSheet(draft:draft,epoch:epoch,session:session) }
        .onChange(of:photos || files || artPick) { _,shown in draft.isPresenting = shown }
        .onChange(of:selection) { _,picked in
            guard !picked.isEmpty, let epoch, epoch == vm.documentEpoch, session == vm.activeChatSessionID else { return }
            selection = []
            let budget = draft.remaining
            draft.load(epoch:epoch,vm:vm) {
                var result = [ChatAttachment](), remaining = budget
                for item in picked {
                    try Task.checkCancellation()
                    guard let transfer = try await item.loadTransferable(type:PickedChatAsset.self) else {
                        throw ChatAttachment.Issue.decode
                    }
                    guard transfer.item.byteCount <= remaining else { throw ChatAttachment.Issue.limit }
                    remaining -= transfer.item.byteCount
                    result.append(transfer.item)
                }
                return result
            }
        }
        .fileImporter(isPresented:$files,allowedContentTypes:types,allowsMultipleSelection:kind == "files" || kind == "sequence") { result in
            guard let epoch, epoch == vm.documentEpoch, session == vm.activeChatSessionID else { return }
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                draft.files(urls,sequence:kind == "sequence",epoch:epoch,vm:vm)
            case .failure(let error):
                let e = error as NSError
                if e.domain != NSCocoaErrorDomain || e.code != NSUserCancelledError {
                    vm.showToast("无法读取所选文件，请检查访问权限。",error:true)
                }
            }
        }
        .onChange(of:vm.documentEpoch) { _,_ in dismissPicker() }
        .onChange(of:vm.activeChatSessionID) { _,_ in dismissPicker() }
        .onChange(of:vm.chatImportKind) { _,request in
            guard !request.isEmpty else { return }
            vm.chatImportKind = ""
            guard ["image","video","audio","sequence","psd","svg","document","exr"].contains(request) else { return }
            choose(request)
        }
    }

    private func dismissPicker() {
        epoch = nil; session = nil; selection = []; photos = false; files = false;artPick=false
    }

    private func choose(_ request: String) {
        guard !draft.isBusy, !photos, !files, draft.available > 0, draft.items.first?.opensDocument != true else {
            vm.showToast("请先处理已选附件。"); return
        }
        guard request != "document" || draft.isEmpty else {
            vm.showToast(ChatAttachment.Issue.document.localizedDescription,error:true); return
        }
        onOpen()
        kind = request; epoch = vm.documentEpoch; session = vm.activeChatSessionID
        switch request {
        case "image", "photos": selection = []; photos = true; return
        case "video": types = [.movie,.video]
        case "audio": types = [.audio]
        case "sequence": types = [.image]
        case "svg": types = [.svg]
        case "psd","exr": types = [UTType(filenameExtension:request) ?? .data]
        case "document": types = [.animuse,.json,ProjectStore.packType,.zip]
        default: types = [.data]
        }
        files = true
    }
}

struct ChatAttachmentStrip: View {
    @EnvironmentObject private var vm: AppModel
    @ObservedObject var draft: ChatAttachmentDraft

    var body: some View {
        if let activity = draft.activity {
            HStack(spacing:8) {
                ProgressView().controlSize(.small)
                Text(activity).font(.footnote)
                Button("取消") { draft.stop() }.frame(minHeight:44)
                    .accessibilityIdentifier("chat.attach.cancel")
            }
            .padding(.horizontal,14).animuseGlass().accessibilityIdentifier("chat.attach.progress")
        } else if !draft.isEmpty && !vm.chatBusy {
            VStack(alignment:.leading,spacing:2) {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:6) {
                        ForEach(Array(draft.items.enumerated()),id:\.element.id) { i,item in
                            HStack(spacing:0) {
                                if item.kind == .photo {
                                    Menu {
                                        Button("作为背景") { draft.setRole(.background,for:item.id) }
                                        Button("作为角色") { draft.setRole(.actor,for:item.id) }
                                    } label: {
                                        label(item,number:i+1)
                                    }
                                    .accessibilityLabel("图片 \(i+1)，短片中作为\(item.role.rawValue)，轻点更改")
                                    .accessibilityIdentifier("chat.attach.role.\(i)")
                                } else if item.kind == .moho {
                                    Menu {
                                        if draft.items.count == 1 {
                                            Button("打开工程副本") { draft.setRole(.open,for:item.id) }
                                        }
                                        Button("作为可编辑角色") { draft.setRole(.actor,for:item.id) }
                                    } label: { label(item,number:i+1) }
                                    .accessibilityLabel("Moho 附件，\(item.role.rawValue)，轻点更改")
                                    .accessibilityIdentifier("chat.attach.role.\(i)")
                                } else if item.kind == .audio {
                                    Menu {
                                        Button("只混音") { draft.setRole(.sound,for:item.id) }
                                        Button("混音并同步当前口型") { draft.setRole(.voice,for:item.id) }
                                    } label: { label(item,number:i+1) }
                                    .accessibilityLabel("音频 \(i+1)，\(item.role.rawValue)，轻点更改")
                                    .accessibilityIdentifier("chat.attach.role.\(i)")
                                } else { label(item,number:i+1) }
                                Button { draft.remove(item.id) } label: {
                                    Image(systemName:"xmark.circle.fill")
                                        .foregroundStyle(Theme.secondary).frame(width:44,height:44).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("移除第 \(i+1) 个附件")
                                .accessibilityIdentifier("chat.attach.remove.\(i)")
                            }
                            .padding(.leading,10).animuseGlass(cornerRadius:17)
                        }
                    }
                }
                .fixedSize(horizontal:false,vertical:true)
                Text(hint).font(.caption2).foregroundStyle(Theme.secondary)
                    .padding(.horizontal,8).accessibilityIdentifier("chat.attach.hint")
            }
            .confirmationDialog("关联本机中的同名音轨？",isPresented:Binding(
                get:{ draft.pendingSoundConsent != nil },
                set:{ if !$0 { draft.pendingSoundConsent = nil } }
            ),titleVisibility:.visible,presenting:draft.pendingSoundConsent) { id in
                Button("打开并关联") {
                    Task { _ = await draft.submit(vm.chatDraft,to:vm,allowExternalAudio:id) }
                }
                Button("取消",role:.cancel) {}
            } message: { _ in
                Text("这个工程不含音源文件。打开后会按文件名关联本应用中的音轨。仅对可信工程继续。")
            }
        }
    }

    private var hint: String {
        if draft.items.first?.kind == .switchTable { return "附一张 .dat 后，可发送「导入口型切换表 口型层名｜片段 UUID｜源帧率 24/1｜到干声末」。先预演，不上传原件。" }
        if draft.items.contains(where:{ $0.role == .voice }) {
            return "仅当前工程：从第 1 帧同步所选人声口型，可撤销。" + (vm.autoSyncCloud ? "工程会同步至 iCloud。" : "")
        }
        let action = draft.items.first?.opensDocument == true ? "单独发送将打开副本" :
            (draft.items.contains(where:{ $0.kind == .photo && !$0.roleWasChosen }) ? "照片默认作背景，点图可设为角色" : "直接发送加到画布，描述短片则用于制作") + (draft.items.contains(where:{ $0.kind == .movie }) ? "，视频仅取画面" : "")
        return action + (vm.autoSyncCloud ? " · 工程会同步至 iCloud" : " · 原文件不发给模型")
    }

    private func label(_ item: ChatAttachment,number: Int) -> some View {
        HStack(spacing:6) {
            if item.kind == .photo {
                ChatAttachmentThumbnail(source:item.inputs[0].bytes).id(item.id)
            } else {
                Image(systemName:icon(item.kind)).foregroundStyle(Theme.accent)
            }
            Text("\(number) · " + (item.kind == .photo && !item.roleWasChosen ? "参考图" : item.summary))
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.text).lineLimit(1)
            if item.kind == .photo || item.kind == .audio { Image(systemName:"chevron.down").font(.caption2) }
        }
        .frame(minHeight:44)
    }

    private func icon(_ kind: ChatAttachment.Kind) -> String {
        switch kind {
        case .movie: return "film"
        case .sequence: return "square.stack.3d.up"
        case .audio: return "waveform"
        case .obj: return "cube"
        case .switchTable: return "list.bullet.rectangle"
        case .moho,.project,.pack: return "doc"
        default: return "photo"
        }
    }
}

private struct ChatAttachmentThumbnail: View {
    let source: Data
    @State private var image: CGImage?
    var body: some View {
        Group {
            if let image { Image(decorative:image,scale:1).resizable().scaledToFill() }
            else { Image(systemName:"photo") }
        }
        .frame(width:30,height:30)
        .clipShape(RoundedRectangle(cornerRadius:6))
        .accessibilityHidden(true)
        .task {
            let bytes = source
            let thumbnail = await Task.detached(priority:.utility) { () -> CGImage? in
                guard let src = CGImageSourceCreateWithData(bytes as CFData,nil) else { return nil }
                let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                             kCGImageSourceCreateThumbnailWithTransform:true,
                                             kCGImageSourceThumbnailMaxPixelSize:96,kCGImageSourceShouldCache:false]
                return CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary)
            }.value
            if !Task.isCancelled { image = thumbnail }
        }
    }
}

@MainActor private struct StudioArtShelfSheet:View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var draft:ChatAttachmentDraft
    let epoch:UUID?,session:UUID?
    @State private var rows=[StudioMotionAsset.Header]()
    @State private var removing:StudioMotionAsset.Header?
    private struct Proposal {
        let review:StudioMotionGeometryReview.Result,revision:Int,base:UUID,target:UUID,source:String,targetDoc:String
        let host:Project,time:Double
    }
    @State private var reviewJob:Task<Void,Never>?
    @State private var proposal:Proposal?
    private func current(_ leaf:UUID)->Bool {
        epoch != nil && epoch==vm.documentEpoch && session==vm.activeChatSessionID && draft.isEmpty &&
        vm.selectedLayer?.id==leaf && !vm.isPlaying && !vm.chatBusy && !vm.portableMediaBusy &&
        !vm.filmAgent.isRunning && !vm.inputActive && !vm.baking && vm.drag==nil && vm.strokePoints.isEmpty
    }
    private func inspect(_ h:StudioMotionAsset.Header,base:UUID,leaf:UUID) {
        guard reviewJob==nil,current(leaf) else {return}
        let host=vm.project,revision=vm.revision,time=vm.currentTime
        reviewJob=Task { @MainActor in
            defer {reviewJob=nil}
            do {
                let old=try StudioMotionShelf.read(base).0,new=try StudioMotionShelf.read(h.id).0
                guard vm.docID != old.header.document,vm.docID != h.document else {throw StudioMotionAsset.GeometryFault.family}
                let result=try await StudioMotionGeometryReview.local.review(new,from:old,leaf:leaf,host:host,time:time)
                try Task.checkCancellation()
                guard current(leaf),vm.revision==revision,vm.currentTime==time,vm.project==host else {throw StudioMotionAsset.GeometryFault.local}
                proposal=Proposal(review:result,revision:revision,base:base,target:h.id,source:old.header.document,targetDoc:h.document,host:host,time:time)
            } catch is CancellationError {} catch {vm.showToast(error.localizedDescription,error:true)}
        }
    }
    private func apply(_ p:Proposal) {
        defer {proposal=nil}
        do {
            let ids=Set(try StudioMotionShelf.rows().map(\.id))
            guard current(p.review.change.leaf),vm.docID != p.source,vm.docID != p.targetDoc,
                  ids.contains(p.base),ids.contains(p.target),vm.revision==p.revision,
                  vm.currentTime==p.time,vm.project==p.host else {throw StudioMotionAsset.GeometryFault.local}
            vm.mutate(label:"迁移选中原画轮廓和节点帧",coalesce:0){$0=p.review.change.project}
            dismiss();vm.showToast("已迁移选中原画的轮廓与原有节点帧；可撤销。")
        } catch {vm.showToast(error.localizedDescription,error:true)}
    }
    func load(){do {rows=Array(try StudioMotionShelf.rows().reversed())}catch{vm.showToast("无法读取本机原画资产架。",error:true)}}
    var body:some View {
        NavigationStack {
            List {
                Section {Text("在原画原任务的「独立原画」登记后出现。加入附件不会发送图片；空文字发送可放入当前画布，配短片指令可用于分镜。静态角色不自动获得骨骼或口型。")}
                if rows.isEmpty {Text("还没有登记原画。")}
                ForEach(rows) { h in
                    Section(h.title+" · "+(h.role == .actor ? "角色":"背景")) {
                        Button("加入本次制作附件") {
                            guard epoch==vm.documentEpoch,session==vm.activeChatSessionID,let epoch,vm.docID != h.document else {vm.showToast("请在另一动画工程取用，不改原母版。",error:true);return}
                            dismiss();draft.load(epoch:epoch,vm:vm) { @MainActor in
                                let (asset,bytes)=try StudioMotionShelf.read(h.id)
                                return [try ChatAttachment(studio:asset,bytes:bytes)]
                            }
                        }.disabled(vm.docID==h.document)
                        if let leaf=vm.selectedLayer,let base=StudioMotionAsset.tagID(leaf,StudioMotionAsset.edition),
                           base != h.id,StudioMotionAsset.tagID(leaf,StudioMotionAsset.owner)==h.origin,draft.isEmpty {
                            if leaf.tags.contains("art-master"),leaf.tags.contains(where:{$0.hasPrefix("art-part:")}) {
                                Button(reviewJob==nil ? "核对轮廓并迁移节点帧…" : "正在本机核对…") {inspect(h,base:base,leaf:leaf.id)}
                                    .disabled(reviewJob != nil || !current(leaf.id))
                            }
                            Button("仅把此版实色更新到选中分层（可撤销）") {
                                guard epoch==vm.documentEpoch,session==vm.activeChatSessionID,vm.selectedLayer?.id==leaf.id,!vm.chatBusy,!vm.portableMediaBusy,!vm.filmAgent.isRunning,!vm.inputActive,!vm.baking,vm.drag==nil,vm.strokePoints.isEmpty else {return}
                                do {
                                    var next=vm.project
                                    let old=try StudioMotionShelf.read(base).0,new=try StudioMotionShelf.read(h.id).0
                                    try new.retint(from:old,leaf:leaf.id,in:&next)
                                    vm.mutate(label:"回填原画分层实色",coalesce:0){$0=next}
                                    dismiss();vm.showToast("已仅更新选中层的实色；绑定、其他层和关键帧未改。")
                                } catch {vm.showToast(error.localizedDescription,error:true)}
                            }
                        }
                        Button("移除登记副本",role:.destructive){removing=h}
                    }
                }
            }.navigationTitle("本机分层原画").toolbar{ToolbarItem(placement:.cancellationAction){Button("关闭"){dismiss()}}}
        }.onAppear{load()}.onDisappear{reviewJob?.cancel();proposal=nil}
        .alert("应用已核对的局部轮廓？",isPresented:Binding(get:{proposal != nil},set:{if !$0 {proposal=nil}}),presenting:proposal){p in
            Button("应用到选中实例"){apply(p)}
            Button("取消",role:.cancel){}
        } message:{p in
            Text("迁移 \(p.review.change.points) 个锚点/控制柄，保留 \(p.review.change.keyCount) 个节点关键帧。已在本机抽查 \(p.review.frames) 帧的合成与隐藏部件对照，不代表审看了所有帧。")
        }
        .confirmationDialog("从本机资产架移除？",isPresented:Binding(get:{removing != nil},set:{if !$0 {removing=nil}}),presenting:removing){h in
            Button("移除这一版",role:.destructive){do{try StudioMotionShelf.remove(h.id);load()}catch{vm.showToast(error.localizedDescription,error:true)}}
            Button("取消",role:.cancel){}
        } message:{ _ in Text("原画和已安装的镜头不变。依赖这版原色作对照的局部回填将被拒绝。")}
    }
}
