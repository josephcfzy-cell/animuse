import Foundation

/// Reuse the normal non-reset merge, but never grant another source ID,
/// remove the old rig graph, or follow newly discovered dependency files.
enum SavedReferenceRefresh {
    enum Problem: LocalizedError {
        case ownership, destructive, dependency
        var errorDescription: String? {
            switch self {
            case .ownership: return "引用或来源已经更改，请用「刷新来源」核对。"
            case .destructive: return "来源更换或移除了原图层、骨骼或引用组，请手动检查后再刷新。"
            case .dependency: return "嵌套来源已变动，请手动逐级确认。"
            }
        }
    }

    /// Separate from the original open-only toggle. Imported/duplicated
    /// documents cannot carry either consent in their project or archive.
    static func permission(_ link:LinkedScene,hostID:String) -> String {
        "animuse.follow-local-saved." + ReferenceShelf.preferenceKey(link,hostID:hostID)
    }

    static func apply(_ receipt:DocumentLibrary.SavedRevision,links:[LinkedScene],
                      host:Project,hostID:String,library:DocumentLibrary) throws -> Project? {
        guard !links.isEmpty, links.count <= 128, receipt.id != hostID, !receipt.id.hasPrefix("animuse-local-rig-"),
              Set(links.map(\.id)).count == links.count,
              links.allSatisfy({ $0.sourceID == receipt.id && host.fileLinkedSceneList.contains($0) })
        else { throw Problem.ownership }
        guard let source = try library.openSavedRevision(receipt) else { return nil }
        let updated = try merge(source:source,sourceID:receipt.id,links:links,host:host,hostID:hostID,savedDate:receipt.modified)
        return library.stillSaved(receipt) ? updated : nil
    }

    /// The same safe, override-preserving operation for a volatile source
    /// value. A nil savedDate retains the previous on-disk source stamp.
    static func merge(source:Project,sourceID:String,links:[LinkedScene],host:Project,
                      hostID:String,savedDate:Date? = nil) throws -> Project? {
        guard !links.isEmpty, links.count <= 128, sourceID != hostID, !sourceID.hasPrefix("animuse-local-rig-"),
              Set(links.map(\.id)).count == links.count,
              links.allSatisfy({ $0.sourceID == sourceID && host.fileLinkedSceneList.contains($0) })
        else { throw Problem.ownership }
        var draft = host
        for old in links {
            try Task.checkCancellation()
            // Missing old UUIDs could be a replacement, a changed graph or
            // a destructive edit. In all three cases, retain the whole host.
            guard old.layers.keys.allSatisfy({ source.layer($0) != nil }),
                  old.bones.keys.allSatisfy({ source.bone($0) != nil })
            else { throw Problem.destructive }
            let edges = try LinkedScenes.dependencies(of:source,root:old.sourceLayerID)
            guard edges.count == old.dependencyList.count,
                  old.dependencyList.allSatisfy({ before in
                      guard let saved = edges.first(where:{ $0.path == before.path }),
                            saved.sourceID == before.sourceID, saved.scopeID == before.scopeID else { return false }
                      guard let time = before.modified else { return true }
                      return (saved.modified ?? .distantPast) >= time
                  }) else { throw Problem.dependency }
            try LinkedScenes.refresh(old.id,source:source,hostID:hostID,in:&draft,modified:savedDate ?? old.sourceModified)
            guard let after = draft.linkedSceneList.first(where:{ $0.id == old.id }), after.groupID == old.groupID,
                  old.layers.allSatisfy({ after.layers[$0.key] == $0.value }),
                  old.bones.allSatisfy({ after.bones[$0.key] == $0.value }),
                  old.rigs.allSatisfy({ after.rigs[$0.key] == $0.value }),
                  old.cuts.allSatisfy({ after.cuts[$0.key] == $0.value }),
                  old.smartBones.allSatisfy({ after.smartBones[$0.key] == $0.value })
            else { throw Problem.destructive }
        }
        // Identical content saved again is not a document edit or an undo.
        // This also prevents feedback between independently saved hosts.
        var comparison = draft
        for old in links {
            if let i = comparison.linkedSceneList.firstIndex(where:{ $0.id == old.id }) {
                comparison.linkedScenes?[i].sourceModified = old.sourceModified
            }
        }
        return comparison == host ? nil : draft
    }
}

/// Coalesce only same-library save receipts. Receipt identity is retained
/// across undo and foreground/background transitions (not across projects).
@MainActor
final class SavedReferenceWatcher {
    typealias Receipt = DocumentLibrary.SavedRevision
    private(set) var active = false
    private(set) var epoch: UUID?
    private(set) var hostID: String?
    private var pending = [String: Receipt]()
    private var consumed = [UUID: Receipt]()
    var task: Task<Void, Never>?
    private(set) var generation = UUID()

    @discardableResult
    func resume(epoch:UUID,hostID:String) -> Bool {
        if self.epoch != epoch || self.hostID != hostID {
            suspend()
            consumed.removeAll()
            self.epoch = epoch
            self.hostID = hostID
        }
        guard !active else { return false }
        active = true
        return true
    }

    func suspend() {
        active = false
        generation = UUID()
        task?.cancel(); task = nil
        pending.removeAll()
    }

    func add(_ receipt: Receipt) {
        guard active else { return }
        if let queued = pending[receipt.id], queued.sequence > receipt.sequence { return }
        pending[receipt.id] = receipt
    }

    func take() -> Receipt? {
        guard active, let next = pending.values.min(by: {
            $0.sequence != $1.sequence ? $0.sequence < $1.sequence : $0.id < $1.id
        }) else { return nil }
        pending.removeValue(forKey:next.id)
        return next
    }

    func alreadyHandled(_ link:LinkedScene,_ receipt:Receipt) -> Bool {
        guard let previous = consumed[link.id], previous.id == receipt.id else { return false }
        return previous.isSameFile(as:receipt) || previous.sequence > receipt.sequence
    }

    func handled(_ links:[LinkedScene],_ receipt:Receipt) {
        for link in links where !alreadyHandled(link,receipt) { consumed[link.id] = receipt }
    }

    func hasNewer(than receipt:Receipt) -> Bool {
        guard let pending = pending[receipt.id] else { return false }
        return pending.sequence > receipt.sequence && !pending.isSameFile(as:receipt)
    }
}

extension AppModel {
    /// Synthetic in-document rigs use a reserved namespace and never acquire
    /// permission to read a file. Physical file receipts are required too.
    private func savedReferenceLinks(_ hostID:String) -> [LinkedScene] {
        project.linkedSceneList.filter {
            $0.sourceID != hostID && !$0.sourceID.hasPrefix("animuse-local-rig-") &&
            referenceFollowsSaves($0)
        }
    }

    func referenceFollowsSaves(_ link: LinkedScene) -> Bool {
        guard let hostID = docID, hostID != link.sourceID,
              !link.sourceID.hasPrefix("animuse-local-rig-") else { return false }
        return UserDefaults.standard.bool(forKey:SavedReferenceRefresh.permission(link,hostID:hostID))
    }

    @discardableResult
    func setReferenceFollowsSaves(_ link:LinkedScene,enabled:Bool) -> Bool {
        guard let hostID = docID, hostID != link.sourceID,
              !link.sourceID.hasPrefix("animuse-local-rig-"),
              project.linkedSceneList.contains(where: {
                  $0.id == link.id && $0.sourceID == link.sourceID && $0.sourceLayerID == link.sourceLayerID
              }) else { return false }
        let key = SavedReferenceRefresh.permission(link,hostID:hostID)
        if enabled { UserDefaults.standard.set(true,forKey:key) }
        else { UserDefaults.standard.removeObject(forKey:key) }
        return true
    }

    /// Catch up on in-app saves when a window (re)enters the foreground.
    /// This needs no directory scan or watch of files outside the app.
    func resumeSavedReferenceRefresh() {
        guard let hostID = docID else { suspendSavedReferenceRefresh(); return }
        guard savedReferenceWatcher.resume(epoch:documentEpoch,hostID:hostID) else { return }
        let ids = Set(savedReferenceLinks(hostID).map(\.sourceID))
        guard !ids.isEmpty else { return }
        let epoch = documentEpoch, generation = savedReferenceWatcher.generation
        Task { @MainActor [weak self] in
            let receipts = await Task.detached(priority:.utility) {
                ProjectStore.library.savedRevisions(ids)
            }.value
            guard let self, self.documentEpoch == epoch, self.docID == hostID,
                  self.savedReferenceWatcher.active, self.savedReferenceWatcher.generation == generation else { return }
            for receipt in receipts { self.receivedSavedReference(receipt) }
        }
    }

    func suspendSavedReferenceRefresh() { savedReferenceWatcher.suspend() }

    func receivedSavedReference(_ receipt:DocumentLibrary.SavedRevision) {
        guard let hostID = docID, hostID != receipt.id,
              savedReferenceWatcher.active, savedReferenceWatcher.epoch == documentEpoch, savedReferenceWatcher.hostID == hostID,
              savedReferenceLinks(hostID).contains(where:{
                  $0.sourceID == receipt.id && !savedReferenceWatcher.alreadyHandled($0,receipt)
              }) else { return }
        savedReferenceWatcher.add(receipt)
        processSavedReferences()
    }

    /// No edit, including undoable disk refresh, can interrupt a live input,
    /// cinematic preview, consent, recording, playback or export transaction.
    var savedReferenceRefreshReady: Bool {
        !portableMediaBusy && pendingStudioHandoff == nil && !inputActive && drag == nil && strokePoints.isEmpty &&
        !baking && !filmAgent.isRunning && !filmAgent.hasDrawingHold && !isPlaying
    }

    private struct SavedReferenceWork {
        let project:Project
        let revision:Int
        let links:[LinkedScene]
    }

    private func processSavedReferences() {
        let watch = savedReferenceWatcher
        guard watch.task == nil, let hostID = docID else { return }
        let epoch = documentEpoch, generation = watch.generation
        watch.task = Task { @MainActor [weak self, weak watch] in
            defer {
                if watch?.generation == generation { watch?.task = nil }
            }
            while !Task.isCancelled {
                guard let state = watch, state.active, state.generation == generation,
                      self?.documentEpoch == epoch, self?.docID == hostID else { return }
                // Only a pending save starts this short wait, never idle
                // polling. A newer in-app save replaces it during a busy edit.
                if self?.savedReferenceRefreshReady == false {
                    try? await Task.sleep(nanoseconds:350_000_000)
                    continue
                }
                guard let receipt = state.take() else { return }
                guard let work = self?.savedReferenceWork(receipt,hostID:hostID) else { continue }
                let read = Task.detached(priority:.utility) {
                    try SavedReferenceRefresh.apply(receipt,links:work.links,host:work.project,
                                                    hostID:hostID,library:ProjectStore.library)
                }
                let result = await withTaskCancellationHandler(operation:{ await read.result },onCancel:{ read.cancel() })
                guard !Task.isCancelled, let model = self, model.documentEpoch == epoch, model.docID == hostID,
                      state.active, state.generation == generation else { return }
                if state.hasNewer(than:receipt) { continue }
                if model.revision != work.revision || !model.savedReferenceRefreshReady ||
                    !work.links.allSatisfy({ model.referenceFollowsSaves($0) }) {
                    // Start from current state after the edit. Revoked links
                    // cannot receive a result from a read begun earlier.
                    if model.savedReferenceLinks(hostID).contains(where:{ $0.sourceID == receipt.id }) {
                        state.add(receipt)
                    }
                    try? await Task.sleep(nanoseconds:200_000_000)
                    continue
                }
                state.handled(work.links,receipt)
                switch result {
                case let .success(next?):
                    model.mutate(label:"同步已保存的工程引用",coalesce:0) { $0 = next }
                    model.showToast("已同步来源保存版本，可撤销")
                case .success(nil): break
                case .failure:
                    model.showToast("未同步来源，已保留原画面。请在「工程引用」中检查来源。",error:true)
                }
            }
        }
    }

    private func savedReferenceWork(_ receipt:DocumentLibrary.SavedRevision,hostID:String) -> SavedReferenceWork? {
        let links = savedReferenceLinks(hostID).filter {
            $0.sourceID == receipt.id && !savedReferenceWatcher.alreadyHandled($0,receipt)
        }
        guard !links.isEmpty else { return nil }
        return .init(project:project,revision:revision,links:links)
    }
}
