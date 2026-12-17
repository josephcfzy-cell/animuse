import Foundation

/// Only IDs selected from the local document shelf are read. JSON/planner input
/// cannot enable refresh, nominate a URL, access a cloud file or write a source.
enum ReferenceShelf {
    enum Request {
        case attach(String, UUID?)
        case refresh(UUID, reset: Bool)
        case relink(UUID, String)
        case unlink(UUID)
        case refreshAll
        case refreshDependencies([LinkedScene])

        var label: String {
            switch self {
            case .attach: return "添加工程引用"
            case .refresh(_, let reset): return reset ? "重置引用内容" : "刷新工程引用"
            case .relink: return "重新关联来源"
            case .unlink: return "解除工程引用"
            case .refreshAll: return "刷新全部引用"
            case .refreshDependencies: return "逐级刷新已列来源"
            }
        }
    }

    struct Option: Identifiable {
        var id: UUID
        var title: String
    }
    struct Preview {
        var id: String
        var name: String
        var roots: [Option]
        var count: Int
        var nestedCount: Int
    }
    struct Result {
        var project: Project
        var focus: UUID?
        var changed: Bool
    }

    private static func read(_ sourceID: String, hostID: String, documents: [DocumentLibrary.DocSummary],
                             from library: DocumentLibrary) throws -> (Project, Date) {
        guard sourceID != hostID, !sourceID.hasPrefix(LinkedScene.liveRigPrefix)
        else { throw LinkedScenes.Problem.selfLink }
        guard let item = documents.first(where: { $0.id == sourceID }) else { throw LinkedScenes.Problem.noSource }
        let p = try library.open(id: item.id).0
        return (p, item.modified)
    }

    static func preview(sourceID: String, hostID: String, in library: DocumentLibrary) throws -> Preview {
        let (p, _) = try read(sourceID, hostID: hostID, documents: library.list(), from: library)
        guard p.layers.contains(where: \.isRenderable) else { throw LinkedScenes.Problem.noVisuals }
        let roots = p.layers.filter { $0.parentID == nil }.map { Option(id: $0.id, title: $0.name) }
        return Preview(id: sourceID, name: p.name, roots: roots, count: p.layers.count, nestedCount:p.fileLinkedSceneList.count)
    }

    static func perform(_ request: Request, host: Project, hostID: String,
                        library: DocumentLibrary) throws -> Result {
        var candidate = host
        var focus: UUID?
        let documents: [DocumentLibrary.DocSummary]
        switch request {
        case .attach, .relink, .refresh: documents = library.list()
        default: documents = []
        }
        switch request {
        case .attach(let sourceID, let root):
            let (source, date) = try read(sourceID, hostID: hostID, documents: documents, from: library)
            let id = try LinkedScenes.attach(source: source, sourceID: sourceID, sourceLayerID: root,
                                             hostID: hostID, to: &candidate, modified: date)
            focus = candidate.linkedSceneList.first { $0.id == id }?.groupID
        case .unlink(let id):
            guard host.fileLinkedSceneList.contains(where:{ $0.id == id }),
                  LinkedScenes.unlink(id, in: &candidate) else { throw LinkedScenes.Problem.changed }
        case .refreshDependencies(let allowed):
            return try refreshDependencies(host:host, hostID:hostID, approved:allowed, library:library)
        case .refreshAll:
            return try refresh(host: host, hostID: hostID, enabled: nil, library: library)
        case .refresh(let id, let reset):
            guard let link = host.fileLinkedSceneList.first(where: { $0.id == id }) else { throw LinkedScenes.Problem.changed }
            let (source, date) = try read(link.sourceID, hostID: hostID, documents: documents, from: library)
            try LinkedScenes.refresh(id, source: source, hostID: hostID, in: &candidate, modified: date, reset: reset)
            focus = link.groupID
        case .relink(let id, let sourceID):
            let (source, date) = try read(sourceID, hostID: hostID, documents: documents, from: library)
            try LinkedScenes.refresh(id, source: source, hostID: hostID, in: &candidate, relinkTo: sourceID, modified: date)
            focus = candidate.linkedSceneList.first { $0.id == id }?.groupID
        }
        return Result(project: candidate, focus: focus, changed: candidate != host)
    }

    /// Read the roots and exactly the displayed, explicitly approved edges.
    /// Resolve from the leaves up in memory. An intermediate project may have
    /// its own overrides and stale children. Never write an intermediate file,
    /// recurse based solely on a document's metadata or walk arbitrary URLs.
    /// A changed manifest causes a reviewed refresh, not implicit wider access.
    static func refreshDependencies(host: Project, hostID: String, approved:[LinkedScene],
                                    library:DocumentLibrary) throws -> Result {
        guard !approved.isEmpty, approved.count <= 32,
              Set(approved.map(\.id)).count == approved.count,
              approved.allSatisfy({ host.fileLinkedSceneList.contains($0) }) else { throw LinkedScenes.Problem.stale }
        let docs = library.list()
        var loaded = [String:(Project, Date, DocumentLibrary.Handle)]()
        var candidate = host
        var totalNodes = 0
        func load(_ id:String) throws -> (Project,Date) {
            try Task.checkCancellation()
            if let pair = loaded[id] { return (pair.0,pair.1) }
            guard id != hostID, loaded.count < 128,
                  let doc = docs.first(where:{ $0.id == id }) else { throw LinkedScenes.Problem.noSource }
            let (p,handle) = try library.open(id:id)
            loaded[id] = (p,doc.modified,handle)
            return (p,doc.modified)
        }
        for target in approved {
            try target.validateDependencies(excluding:hostID)
            let permitted = Dictionary(uniqueKeysWithValues:target.dependencyList.map { ($0.path,$0) })
            var seen = Set<[UUID]>()
            func resolve(_ id:String, root:UUID?, path:[UUID], ancestors:Set<String>) throws -> (Project,Date) {
                totalNodes += 1
                guard totalNodes <= 256, path.count <= 7, !ancestors.contains(id) else { throw LinkedScenes.Problem.nested }
                var (p,date) = try load(id)
                let edges = try LinkedScenes.dependencies(of:p, root:root).filter { $0.depth == 1 }
                // Confirm all direct edges in this project before following any.
                for child in edges {
                    let next = path + child.path
                    guard let prior = permitted[next], prior.sourceID == child.sourceID,
                          prior.scopeID == child.scopeID, seen.insert(next).inserted else {
                        throw LinkedScenes.Problem.dependencyChanged
                    }
                }
                for child in edges {
                    let (dependency,stamp) = try resolve(child.sourceID,root:child.scopeID,
                        path:path + child.path, ancestors:ancestors.union([id]))
                    try LinkedScenes.refresh(child.path[0], source:dependency, hostID:id, in:&p, modified:stamp)
                }
                return (p,date)
            }
            let (p,date) = try resolve(target.sourceID,root:target.sourceLayerID,path:[],ancestors:[hostID])
            guard seen.count == permitted.count else { throw LinkedScenes.Problem.dependencyChanged }
            try LinkedScenes.refresh(target.id, source:p, hostID:hostID, in:&candidate, modified:date)
        }
        try Task.checkCancellation()
        try library.checkReadSet(loaded.values.map { $0.2 })
        return Result(project:candidate, focus:approved.count == 1 ? approved[0].groupID : nil, changed:candidate != host)
    }

    /// Atomic across a batch. Keep the last good scene if *any* required source
    /// is missing or can't merge. The same local source is read once per batch.
    static func refresh(host: Project, hostID: String, enabled: Set<UUID>?,
                        library: DocumentLibrary) throws -> Result {
        var candidate = host
        let docs = library.list()
        var loaded = [String: (Project, Date)]()
        for link in host.fileLinkedSceneList {
            try Task.checkCancellation()
            if let enabled {
                guard enabled.contains(link.id) else { continue }
                guard let doc = docs.first(where: { $0.id == link.sourceID }) else { throw LinkedScenes.Problem.noSource }
                if link.sourceModified == doc.modified { continue }
            }
            if loaded[link.sourceID] == nil {
                loaded[link.sourceID] = try read(link.sourceID, hostID: hostID, documents: docs, from: library)
            }
            guard let (source, modified) = loaded[link.sourceID] else { throw LinkedScenes.Problem.noSource }
            // Never silently downgrade a previously deep-refreshed leaf just
            // because an intermediate source got a newer save for another edit.
            if enabled != nil, !link.dependencyList.isEmpty {
                let saved = try LinkedScenes.dependencies(of:source,root:link.sourceLayerID)
                guard saved.count == link.dependencyList.count, link.dependencyList.allSatisfy({ old in
                    guard let edge = saved.first(where: { $0.path == old.path }), edge.sourceID == old.sourceID,
                          edge.scopeID == old.scopeID else { return false }
                    if let previous = old.modified { return (edge.modified ?? .distantPast) >= previous }
                    return true
                }) else { throw LinkedScenes.Problem.dependencyChanged }
            }
            try LinkedScenes.refresh(link.id, source: source, hostID: hostID, in: &candidate, modified: modified)
        }
        return Result(project: candidate, focus: nil, changed: candidate != host)
    }

    /// Opt-in is local to this device, host document, instance, source and scope.
    /// A duplicated/downloaded project has a fresh host ID, so an imported
    /// reference cannot turn on library access simply by supplying metadata.
    static func preferenceKey(_ link: LinkedScene, hostID: String) -> String {
        let components = [hostID, link.id.uuidString, link.sourceID, link.sourceLayerID?.uuidString ?? "*"]
        let token = Data(components.joined(separator: "\0").utf8).base64EncodedString()
        return "animuse.linked-scenes.v1." + token
    }
}

extension AppModel {
    func referenceAutoEnabled(_ link: LinkedScene) -> Bool {
        guard !link.isLiveRig, let id = docID else { return false }
        return UserDefaults.standard.bool(forKey: ReferenceShelf.preferenceKey(link, hostID: id))
    }

    func setReferenceAuto(_ link: LinkedScene, enabled: Bool) {
        guard !link.isLiveRig, let id = docID,
              project.fileLinkedSceneList.contains(where: { $0.id == link.id && $0.sourceID == link.sourceID })
        else { return }
        let key = ReferenceShelf.preferenceKey(link, hostID: id)
        if enabled { UserDefaults.standard.set(true, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// Local placement never opens the shelf. Unavailable source files are
    /// not a reason to prevent a move, a cut, or a non-destructive undo.
    func placeReference(_ id:UUID, at time:Double, x:Double, y:Double, scale:Double, rotation:Double, opacity:Double) throws {
        var draft = project
        try LinkedScenes.place(id,at:time,x:x,y:y,scale:scale,rotation:rotation,opacity:opacity,in:&draft)
        guard draft != project else { return }
        pause()
        mutate(label:"引用组机位",coalesce:0) { $0 = draft }
        if let link = draft.linkedSceneList.first(where: { $0.id == id }) { selectLayer(link.groupID) }
    }

    func previewReferenceSource(_ sourceID: String) async throws -> ReferenceShelf.Preview {
        guard let id = docID else { throw LinkedScenes.Problem.stale }
        let epoch = documentEpoch
        try Task.checkCancellation()
        let load = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try ReferenceShelf.preview(sourceID: sourceID, hostID: id, in: ProjectStore.library)
        }
        let preview = try await withTaskCancellationHandler(operation:{ try await load.value }, onCancel:{ load.cancel() })
        guard !Task.isCancelled, documentEpoch == epoch, docID == id else { throw LinkedScenes.Problem.stale }
        return preview
    }

    func editReference(_ request: ReferenceShelf.Request) async throws {
        guard let id = docID else { throw LinkedScenes.Problem.stale }
        let epoch = documentEpoch, start = revision, snapshot = project
        try Task.checkCancellation()
        let load = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try ReferenceShelf.perform(request, host: snapshot, hostID: id, library: ProjectStore.library)
        }
        let result = try await withTaskCancellationHandler(operation:{ try await load.value }, onCancel:{ load.cancel() })
        guard !Task.isCancelled, documentEpoch == epoch, revision == start, docID == id else {
            throw LinkedScenes.Problem.stale
        }
        if result.changed {
            pause()
            mutate(label: request.label, coalesce: 0) { $0 = result.project }
            if let focus = result.focus { selectLayer(focus) }
            else if let b = selection.boneID, project.bone(b) == nil { selection = .none }
            else if let l = selection.layerID, project.layer(l) == nil { selection = .none }
            showToast("已" + request.label)
        } else { showToast("引用与本机来源一致") }
    }

    func refreshReferencesOnOpen() {
        guard let id = docID, !project.fileLinkedSceneList.isEmpty else { return }
        let enabled = Set(project.fileLinkedSceneList.filter { referenceAutoEnabled($0) }.map(\.id))
        guard !enabled.isEmpty else { return }
        let epoch = documentEpoch, start = revision, snapshot = project
        Task { @MainActor [weak self] in
            do {
                let result = try await Task.detached(priority: .utility) {
                    try ReferenceShelf.refresh(host: snapshot, hostID: id, enabled: enabled, library: ProjectStore.library)
                }.value
                guard let self, self.documentEpoch == epoch, self.docID == id, result.changed else { return }
                guard self.revision == start, snapshot.fileLinkedSceneList.allSatisfy({
                    !enabled.contains($0.id) || self.referenceAutoEnabled($0)
                }) else {
                    self.showToast("工作台已改变，保留本地画面。请在「工程引用」中手动刷新。")
                    return
                }
                self.mutate(label: "打开时刷新引用", coalesce: 0) { $0 = result.project }
                self.showToast("工程引用已刷新，可撤销")
            } catch {
                guard let self, self.documentEpoch == epoch, self.docID == id else { return }
                self.showToast("未自动刷新，保留本地画面：" + error.localizedDescription, error: true)
            }
        }
    }
}

extension ReferenceShelf {
    /// These are local edits, *not* file requests. Never pass model-supplied
    /// paths to the reference shelf or alter auto-refresh permissions.
    enum PlateEdit {
        case bind(UUID, UUID, UUID, UUID, Double)
        case restore(LinkedScene.PlatePair)
        case detach(LinkedScene.PlatePair)
        case light(UUID, Double, Vec2, Double, String, Double)

        var label: String {
            switch self {
            case .bind: return "关联布景灯光"
            case .restore: return "还原布景灯光"
            case .detach: return "解除布景灯光"
            case .light: return "添加照明键"
            }
        }
        func apply(in p: inout Project) throws {
            switch self {
            case let .bind(bg, lamp, target, light, offset):
                try LinkedScenes.Continuity.bind(set:bg,light:lamp,to:target,light,offset:offset,in:&p)
            case .restore(let pair):
                try LinkedScenes.Continuity.change(set:pair.targetSet,light:pair.targetLight,detach:false,in:&p)
            case .detach(let pair):
                try LinkedScenes.Continuity.change(set:pair.targetSet,light:pair.targetLight,detach:true,in:&p)
            case let .light(id, time, center, radius, rgb, gain):
                try LinkedScenes.Continuity.lightKey(id,at:time,center:center,radius:radius,rgb:rgb,gain:gain,in:&p)
            }
        }
    }
}

extension AppModel {
    func editPlate(_ request: ReferenceShelf.PlateEdit, epoch: UUID, revision expected: Int) throws {
        guard documentEpoch == epoch, revision == expected else { throw LinkedScenes.Problem.stale }
        var draft = project
        try request.apply(in:&draft)
        guard draft != project else { showToast("画稿已一致"); return }
        pause()
        mutate(label:request.label,coalesce:0) { $0 = draft }
        showToast("已" + request.label)
    }
}

/// Pure current-project commands, never a request for access to another
/// document. A restored/removed override is a single undo transaction.
extension AppModel {
    enum LocalReferenceEdit {
        case create(UUID)
        case restore(UUID, LocalLayerReference.Channel?)
        case release(UUID)
        case createRig(UUID)
        case releaseRig(UUID)
        case rigChannel(UUID, sourceBone: UUID, channel: BoneProperty, edit: LinkedScenes.LiveRigChannelEdit)
        case rigLayerChannel(UUID, sourceLayer: UUID, channel: LayerProperty, edit: LinkedScenes.LiveRigChannelEdit)
        case rigVisibility(UUID, sourceLayer: UUID, edit: LinkedScenes.LiveRigVisibilityEdit)
        case rigDrawing(UUID, sourceLayer: UUID, edit: LinkedScenes.LiveRigDrawingEdit)
        case rigPoint(UUID, sourceLayer: UUID, edit: LinkedScenes.LiveRigPointEdit)

        var label: String {
            switch self {
            case .create: return "新建实时图层引用"
            case .restore(_, let channel): return "恢复来源：" + (channel?.title ?? "全部通道")
            case .release: return "解除本地图层引用"
            case .createRig: return "新建实时角色引用"
            case .releaseRig: return "解除实时角色引用"
            case .rigChannel(_, _, let channel, let edit):
                switch edit {
                case .key: return "引用实例打键：" + channel.title
                case .deleteKey: return "删除引用关键帧：" + channel.title
                case .followSource: return "引用通道恢复跟随：" + channel.title
                }
            case .rigLayerChannel(_, _, let channel, let edit):
                switch edit {
                case .key: return "引用实例图层打键：" + channel.title
                case .deleteKey: return "删除引用图层关键帧：" + channel.title
                case .followSource: return "引用图层通道恢复跟随：" + channel.title
                }
            case .rigVisibility: return "编辑引用实例显隐"
            case .rigDrawing: return "编辑引用实例换画"
            case .rigPoint: return "编辑引用实例节点"
            }
        }
    }

    @discardableResult func editLocalReference(_ request: LocalReferenceEdit, epoch: UUID,
                                               revision expected: Int) throws -> UUID {
        guard documentEpoch == epoch, revision == expected else { throw LocalLayerReference.Problem.changed }
        var draft = project
        let focus: UUID
        switch request {
        case .create(let source): focus = try draft.makeLayerReference(to:source)
        case .restore(let id, let channel):
            try draft.resetLayerReference(id,channel:channel)
            focus = id
        case .release(let id):
            try draft.unlinkLayerReference(id)
            focus = id
        case .createRig(let id):
            focus = try draft.makeRigReference(to:id)
        case .releaseRig(let id):
            try draft.unlinkRigReference(id)
            focus = id
        case .rigChannel(let wrapper, let sourceBone, let channel, let edit):
            try draft.editRigReferenceChannel(wrapper,sourceBone:sourceBone,channel:channel,edit:edit)
            focus = wrapper
        case .rigLayerChannel(let wrapper, let sourceLayer, let channel, let edit):
            try draft.editRigReferenceLayerChannel(wrapper,sourceLayer:sourceLayer,channel:channel,edit:edit)
            focus = wrapper
        case .rigVisibility(let wrapper, let sourceLayer, let edit):
            try draft.editRigReferenceVisibility(wrapper,sourceLayer:sourceLayer,edit:edit)
            focus = wrapper
        case .rigDrawing(let wrapper, let sourceLayer, let edit):
            try draft.editRigReferenceDrawing(wrapper,sourceLayer:sourceLayer,edit:edit)
            focus = wrapper
        case .rigPoint(let wrapper, let sourceLayer, let edit):
            try draft.editRigReferencePoint(wrapper,sourceLayer:sourceLayer,edit:edit)
            focus = wrapper
        }
        try ProjectFile.validate(draft)
        pause()
        mutate(label:request.label,coalesce:0) { $0 = draft }
        selectLayer(focus)
        return focus
    }
}

/// The inspector works in authored layer space, before skeleton, camera,
/// masks and painter order. A draft replaces just one sampled coordinate
/// relative to the original; it never accumulates on the instance offset.
struct LiveRigPointPreview {
    let source:VectorShape
    let instance:VectorShape
    let selected:PointRef
    let origin:Vec2
    let delta:Vec2
    let extent:Rect

    init?(project p:Project, wrapper:UUID, sourceLayer:UUID, point:PointRef, frame:Int, delta:Vec2) {
        guard let frames = p.frameClock.count(seconds:p.duration), (0..<frames).contains(frame) else { return nil }
        let t = p.frameClock.seconds(frame)
        guard let link = p.liveRigReferences.first(where:{ $0.groupID == wrapper }),
              let copyID = link.layers[sourceLayer], let original = p.layer(sourceLayer),
              LinkedScenes.canEditLiveRigPoints(original),
              let a = original.vectorArt(at:t,samplingPaint:false),
              let b = p.layer(copyID)?.vectorArt(at:t,samplingPaint:false),
              a.shapes.indices.contains(point.shape), a.pointTopology == b.pointTopology,
              let start = PointEditing.points(in:a).first(where:{ $0.ref == point })?.position,
              LinkedScenes.liveRigPointRange.contains(delta.x), LinkedScenes.liveRigPointRange.contains(delta.y),
              VectorPointAnimation.valid(start+delta) else { return nil }
        source = a.shapes[point.shape]; instance = b.shapes[point.shape]
        selected = PointRef(shape:0,command:point.command,role:point.role)
        origin = start; self.delta = delta
        let positions = PointEditing.points(in:VectorArt(shapes:[source,instance])).map(\.position)
        extent = Rect.bounding(points:positions + [start+delta])
    }

    func proposed(_ offset:Vec2) -> VectorShape {
        var art = VectorArt(shapes:[instance])
        PointEditing.move(selected,in:&art,to:origin+offset,moveHandles:false)
        return art.shapes[0]
    }

    func drag(_ translation:Vec2, scale:Double) -> Vec2 {
        guard scale.isFinite, scale > 0 else { return delta }
        let next = delta + translation/scale
        let range = LinkedScenes.liveRigPointRange
        func limit(_ x:Double) -> Double { min(range.upperBound,max(range.lowerBound,x)) }
        let value = Vec2(limit(next.x),limit(next.y))
        return VectorPointAnimation.valid(origin+value) ? value : delta
    }
}

extension AppModel {
    /// The sheet supplies the exact reviewed project epoch/revision. Do not
    /// apply a transfer to a newly selected project or a changed recipient.
    @discardableResult func transferRigTake(from:UUID, to:UUID, epoch:UUID, revision expected:Int) throws -> UUID {
        guard documentEpoch == epoch, revision == expected else { throw LocalLayerReference.Problem.changed }
        var draft = project
        try LinkedScenes.transferRigTake(from:from,to:to,in:&draft)
        pause()
        mutate(label:"复制角色实例表演",coalesce:0) { $0 = draft }
        selection = .layer(to)
        return to
    }

    @discardableResult func copyRigScalarSpan(from donor:UUID, to target:UUID, source:UUID,
                                              axis:LinkedScenes.RigScalarAxis, span:LinkedScenes.RigScalarSpan,
                                              preserveOutside:Bool = false, relative:Bool = false, paired:Bool = false, epoch:UUID, revision expected:Int) throws -> UUID {
        guard documentEpoch == epoch, revision == expected else { throw LocalLayerReference.Problem.changed }
        var draft = project
        try LinkedScenes.transferRigScalarSpan(from:donor,to:target,source:source,axis:axis,span:span,
                                               preserveOutside:preserveOutside,relative:relative,paired:paired,in:&draft)
        pause()
        mutate(label:relative ? "相对粘贴实例轴段" : (preserveOutside ? "粘贴实例轴段" : "移植角色实例轴"),coalesce:0) { $0 = draft }
        selection = .layer(target)
        return target
    }

    @discardableResult func pasteRigStepSpan(from donor:UUID, to target:UUID, source:UUID,
                                             axis:LinkedScenes.RigDiscreteAxis, span:LinkedScenes.RigStepSpan,
                                             epoch:UUID, revision expected:Int) throws -> UUID {
        guard documentEpoch == epoch, revision == expected else { throw LocalLayerReference.Problem.changed }
        var draft = project
        try LinkedScenes.pasteRigStepSpan(from:donor,to:target,source:source,axis:axis,span:span,in:&draft)
        pause()
        mutate(label:"粘贴实例阶跃",coalesce:0) { $0 = draft }
        selection = .layer(target)
        return target
    }

    @discardableResult func pasteRigPointSpan(from donor:UUID, to target:UUID, source:UUID,
                                              point:PointRef, span:LinkedScenes.RigScalarSpan,
                                              epoch:UUID, revision expected:Int) throws -> UUID {
        guard documentEpoch == epoch, revision == expected else { throw LocalLayerReference.Problem.changed }
        var draft = project
        try LinkedScenes.pasteRigPointSpan(from:donor,to:target,source:source,point:point,span:span,in:&draft)
        pause()
        mutate(label:"粘贴实例节点段",coalesce:0) { $0 = draft }
        selection = .layer(target)
        return target
    }
}
