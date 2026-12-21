import Foundation

/// An in-process broker of *open* editors, not a project library or a file
/// watcher. Change notices never carry artwork, project names or a payload.
@MainActor
final class LiveReferenceDrafts {
    static let shared = LiveReferenceDrafts()
    static let changed = Notification.Name("animuse.local-draft-reference.changed")

    struct Editor: Hashable, Sendable {
        let window:UUID
        let document:String
        let epoch:UUID
    }

    struct Stamp: Hashable, Sendable {
        let sequence:UInt64
        let revision:Int
    }

    struct Permit: Identifiable, Hashable, Sendable {
        let id:UUID
        let host:Editor
        let source:Editor
        let link:UUID
        let group:UUID
        let scope:UUID?
        fileprivate let offer:UUID

        func addresses(_ candidate:LinkedScene) -> Bool {
            !candidate.isLiveRig && candidate.id == link && candidate.groupID == group &&
                candidate.sourceID == source.document && candidate.sourceLayerID == scope
        }
    }

    struct Snapshot {
        let stamp:Stamp
        let project:Project
    }

    enum NotReady: LocalizedError {
        case unavailable, ambiguous, optIn, paused, expired, mismatch, budget
        var errorDescription: String? {
            switch self {
            case .unavailable: return "请在另一个本机窗口打开这个引用的来源工程。"
            case .ambiguous: return "来源工程在多个窗口打开。请只保留一个来源窗口，然后重开预览。"
            case .optIn: return "请先在来源窗口的「工程引用」里开启「允许预览本窗口草稿」。"
            case .paused: return "两个窗口都需留在前台，至少一个处于活动状态。"
            case .expired: return "预览授权已结束。请核对来源窗口后重新打开。"
            case .mismatch: return "工程或引用已改变；未显示旧草稿。"
            case .budget: return "本机草稿超出实时预览规模。请改为手动刷新已保存的版本。"
            }
        }
    }

    private struct Window {
        let editor:Editor
        var visible:Bool
        var active:Bool
        var revision:Int
        var sequence:UInt64
        var offer:UUID?
        // Project is a value snapshot (copy-on-write); nil until permission.
        var draft:Project?
    }

    private var windows = [UUID:Window]()
    private var permits = [UUID:Permit]()
    private var sequence:UInt64 = 0

    private func signal() {
        NotificationCenter.default.post(name:Self.changed,object:self)
    }

    private func tick() -> UInt64 {
        sequence &+= 1
        return sequence
    }

    func register(_ editor:Editor,revision:Int,visible:Bool,active:Bool) {
        guard ProjectFile.isFileName(editor.document), !editor.document.hasPrefix("animuse-local-rig-") else {
            remove(editor.window)
            return
        }
        let before = windows[editor.window]
        let same = before?.editor == editor
        if same, let before, revision < before.revision { return }
        // A new document, background window, or an unannounced revision
        // cannot inherit permission or an author snapshot.
        let exact = same && before?.revision == revision
        let offer = exact && visible ? before?.offer : nil
        let draft = offer != nil ? before?.draft : nil
        if !exact || !visible {
            permits = permits.filter { $0.value.host.window != editor.window && $0.value.source.window != editor.window }
        }
        if same && before?.visible == visible && before?.active == active && before?.revision == revision { return }
        windows[editor.window] = Window(editor:editor,visible:visible,active:active,revision:revision,
                                        sequence:tick(),offer:offer,draft:draft)
        // Do not recreate an old permit when a duplicate editor later closes.
        if windows.values.filter({ $0.editor.document == editor.document }).count > 1 {
            permits = permits.filter { $0.value.source.document != editor.document }
        }
        signal()
    }

    func remove(_ window:UUID) {
        guard windows.removeValue(forKey:window) != nil else { return }
        permits = permits.filter { $0.value.host.window != window && $0.value.source.window != window }
        signal()
    }

    func setOffered(_ editor:Editor,revision:Int,enabled:Bool,draft:@autoclosure () -> Project) -> Bool {
        guard var row = windows[editor.window], row.editor == editor else { return false }
        if enabled {
            guard row.visible, row.revision == revision,
                  windows.values.filter({ $0.editor.document == editor.document }).count == 1 else { return false }
            if row.offer != nil { return true }
            guard windows.values.filter({ $0.offer != nil }).count < 8 else { return false }
            row.offer = UUID()
            row.draft = draft()
        } else {
            row.offer = nil
            row.draft = nil
            permits = permits.filter { $0.value.source != editor }
        }
        row.sequence = tick()
        windows[editor.window] = row
        signal()
        return true
    }

    func isOffered(_ editor:Editor) -> Bool {
        guard let row = windows[editor.window], row.visible, row.editor == editor else { return false }
        return row.offer != nil
    }

    func advanced(_ editor:Editor,revision:Int,draft:@autoclosure () -> Project) {
        guard var row = windows[editor.window], row.editor == editor, revision > row.revision else { return }
        row.revision = revision
        row.sequence = tick()
        if row.offer != nil && row.visible { row.draft = draft() }
        windows[editor.window] = row
        if row.offer != nil && row.visible { signal() }
    }

    /// A permit addresses exactly one reference in exactly one receiver.
    /// It grants neither arbitrary source reads nor access to disk.
    func begin(host:Editor,link:LinkedScene) throws -> Permit {
        guard let receiver = windows[host.window], receiver.editor == host, receiver.visible,
              !link.isLiveRig, !link.sourceID.hasPrefix("animuse-local-rig-"),
              link.sourceID != host.document else { throw NotReady.mismatch }
        let matches = windows.values.filter { $0.editor.document == link.sourceID }
        guard matches.count <= 1 else { throw NotReady.ambiguous }
        guard let source = matches.first else { throw NotReady.unavailable }
        guard source.visible, receiver.active || source.active else { throw NotReady.paused }
        guard let offer = source.offer else { throw NotReady.optIn }
        guard permits.count < 16 else { throw NotReady.budget }
        let permit = Permit(id:UUID(),host:host,source:source.editor,link:link.id,group:link.groupID,
                            scope:link.sourceLayerID,offer:offer)
        permits[permit.id] = permit
        return permit
    }

    func end(_ permit:Permit) { permits.removeValue(forKey:permit.id) }

    private func writer(_ permit:Permit) throws -> Window {
        let matches = windows.values.filter { $0.editor.document == permit.source.document }
        guard matches.count <= 1 else { throw NotReady.ambiguous }
        guard permits[permit.id] == permit, let source = matches.first, source.editor == permit.source,
              source.offer == permit.offer, let receiver = windows[permit.host.window],
              receiver.editor == permit.host else { throw NotReady.expired }
        guard source.visible,receiver.visible,source.active || receiver.active else { throw NotReady.paused }
        return source
    }

    // Peeking at a sequence can never fetch source content.
    func stamp(_ permit:Permit) throws -> Stamp {
        let source = try writer(permit)
        return Stamp(sequence:source.sequence,revision:source.revision)
    }

    func fetch(_ permit:Permit,expecting expected:Stamp) throws -> Snapshot {
        let source = try writer(permit)
        guard expected.sequence == source.sequence, expected.revision == source.revision,
              let draft = source.draft else { throw NotReady.mismatch }
        return Snapshot(stamp:expected,project:draft)
    }
}

enum LiveDraftReferenceFrame {
    /// Pure native merge. A rejected, ambiguous or modified reference can
    /// keep showing its saved host, never a partial application.
    static func make(host:Project,hostID:String,link:LinkedScene,source:Project) throws -> Project {
        guard host.layers.count <= 2048, source.layers.count <= 2048,
              host.bones.count <= 1024, source.bones.count <= 1024 else { throw LiveReferenceDrafts.NotReady.budget }
        var budget = 128 * 1_048_576
        for asset in host.assets + source.assets {
            guard asset.pngBase64.utf8.count <= budget else { throw LiveReferenceDrafts.NotReady.budget }
            budget -= asset.pngBase64.utf8.count
        }
        return try SavedReferenceRefresh.merge(source:source,sourceID:link.sourceID,links:[link],host:host,hostID:hostID) ?? host
    }
}

extension AppModel {
    var draftReferenceEditor:LiveReferenceDrafts.Editor? {
        guard let id = docID else { return nil }
        return .init(window:liveReferenceWindowID,document:id,epoch:documentEpoch)
    }

    func registerDraftReferenceWindow(visible:Bool,active:Bool) {
        let hub = LiveReferenceDrafts.shared
        guard let editor = draftReferenceEditor else { hub.remove(liveReferenceWindowID); return }
        hub.register(editor,revision:revision,visible:visible,active:active)
    }

    func unregisterDraftReferenceWindow() { LiveReferenceDrafts.shared.remove(liveReferenceWindowID) }

    func advanceDraftReferenceVersion() {
        if let editor = draftReferenceEditor { LiveReferenceDrafts.shared.advanced(editor,revision:revision,draft:project) }
    }

    var offersLiveReferenceDraft:Bool {
        draftReferenceEditor.map { LiveReferenceDrafts.shared.isOffered($0) } ?? false
    }

    @discardableResult
    func offerLiveReferenceDraft(_ enabled:Bool) -> Bool {
        guard let editor = draftReferenceEditor, !enabled || (!inputActive && drag == nil && strokePoints.isEmpty) else { return false }
        return LiveReferenceDrafts.shared.setOffered(editor,revision:revision,enabled:enabled,draft:project)
    }

    func beginLiveReferencePreview(_ link:LinkedScene) throws -> LiveReferenceDrafts.Permit {
        guard let host = draftReferenceEditor, project.fileLinkedSceneList.contains(link) else {
            throw LiveReferenceDrafts.NotReady.mismatch
        }
        return try LiveReferenceDrafts.shared.begin(host:host,link:link)
    }

    func livePreviewLink(_ permit:LiveReferenceDrafts.Permit) -> LinkedScene? {
        guard draftReferenceEditor == permit.host else { return nil }
        return project.fileLinkedSceneList.first(where:{ permit.addresses($0) })
    }
}
