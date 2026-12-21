import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    // MARK: - Multi-document

    var lastDocID: String? {
        get { UserDefaults.standard.string(forKey: "doc.last") }
        set { UserDefaults.standard.set(newValue, forKey: "doc.last") }
    }

    func bootstrapDocument() {
        ProjectStore.probeCloudDirectory { [weak self] ok in self?.cloudAvailable = ok }
        let library = ProjectStore.library
        let wanted = openDocID ?? lastDocID
        if let wanted, let (p, handle) = try? library.open(id: wanted) {
            activateDocument(p, handle: handle)
            return
        }
        let documents = library.list()
        for entry in documents where entry.id != wanted {
            if let (p, handle) = try? library.open(id: entry.id) {
                activateDocument(p, handle: handle)
                if wanted != nil { showToast("上次的工程暂时打不开，已打开其他工程。原文件未改动。", error: true) }
                return
            }
        }
        // Existing unreadable documents must not be overwritten by a stale global snapshot.
        let legacy = documents.isEmpty ? ProjectStore.loadAutosave() : nil
        let p = legacy ?? SampleProject.blank()
        let handle = DocumentLibrary.draft(name: p.name)
        do {
            try library.save(p, to: handle)
            activateDocument(p, handle: handle)
            if wanted != nil || !documents.isEmpty {
                let fallback = legacy == nil ? "已打开独立空白工程" : "已从旧自动保存恢复副本"
                showToast("原工程暂时打不开，原文件未改动。\(fallback)。", error: true)
            }
        } catch {
            activateDocument(p, handle: handle, persisted: false)
            showToast("当前工程尚未保存：\(error.localizedDescription)", error: true)
        }
    }

    /// Commit the UI switch only after the destination is ready. Never call
    /// changed() here: simply opening a project must not rewrite its file.
    private func activateDocument(_ next: Project, handle: DocumentLibrary.Handle, persisted: Bool = true, carryingChat: ChatTaskRecord? = nil) {
        endMediaWatch()
        cancelPendingAutosave()
        pause()
        cancelExport()
        exportResult = nil
        speechTask?.cancel()
        speechTask = nil
        speechQueue.removeAll()
        recorder?.cancel()
        recorder = nil
        isRecording = false
        audioRequestID = UUID()
        documentEpoch = UUID()
        documentHandle = handle
        docID = handle.id
        documentSavePending = !persisted
        project = next
        documentName = next.name
        if persisted { lastDocID = handle.id }

        history = History()
        selection = .none
        selectedKeys.removeAll()
        selectedPoint = nil
        selectedMarker = nil
        traceSettings = TraceSettings()
        traceLog = StudioTrace.Log()
        weightBoneID = nil
        drag = nil
        strokePoints.removeAll()
        strokeForces.removeAll()
        currentTime = 0
        fitView()
        lastStudioReceipt = nil
        lastPictureResult = nil
        lastReport = nil
        lastPlan = PlanSpec()
        lastPlanStart = 0
        lastPlanEnd = 0
        waveform = nil
        waveformAudio = nil
        attachAudioPlayer()
        revision &+= 1
        activateChatTasks(carrying:carryingChat)
        renderer?.prewarm(project: project)
        if persisted { refreshReferencesOnOpen() }
    }

    private func canLeaveDocument() -> Bool {
        guard !isRecording else {
            showToast("请先结束录音，再切换工程。", error: true)
            return false
        }
        return flushDocumentIfNeeded()
    }

    @discardableResult
    func createDocument(_ candidate: Project, carryingChat: Bool = false) -> Bool {
        guard canLeaveDocument() else { return false }
        let conversation = carryingChat ? chatBook.active : nil
        let handle = DocumentLibrary.draft(name: candidate.name)
        do {
            let data = try ProjectStore.library.save(candidate, to: handle)
            activateDocument(candidate, handle: handle, carryingChat:conversation)
            if autoSyncCloud { queueCloudCopy(data, id: handle.id) }
            return true
        } catch {
            showToast("无法保存新工程：\(error.localizedDescription)", error: true)
            return false
        }
    }

    /// A series publication has already been persisted and acknowledged by
    /// its manifest. Only activate that validated local handle; save or sync
    /// from the ordinary editor path later, never duplicate during adoption.
    @discardableResult
    func activatePublishedDocument(_ publication:DocumentLibrary.PublishedDocument,
                                   carryingChat:Bool = false) -> Bool {
        if docID == publication.handle.id { return true }
        guard canLeaveDocument(),ProjectStore.library.matchesCurrent(publication.handle) else { return false }
        let conversation = carryingChat ? chatBook.active : nil
        activateDocument(publication.project,handle:publication.handle,carryingChat:conversation)
        return true
    }

    @discardableResult
    func newDocument(_ kind: String) -> Bool {
        let p: Project
        switch kind {
        case "blank", "": p = SampleProject.blank()
        default:
            showToast("没有可套用的工程模板。请使用空白工程，再导入素材或让 AI 绘制原创角色与场景。", error: true)
            return false
        }
        guard createDocument(p) else { return false }
        DiagLog.note("工程", "新建 \(kind)")
        showToast("已新建工程 \(p.name)")
        return true
    }

    func openDocument(id: String) {
        guard id != docID, canLeaveDocument() else { return }
        do {
            let (p, handle) = try ProjectStore.library.open(id: id)
            activateDocument(p, handle: handle)
            DiagLog.note("工程", "打开 \(p.name)")
            showDocumentOpened("已打开 \(p.name)")
        } catch {
            showToast("打开失败：\(error.localizedDescription)", error: true)
        }
    }

    private func showDocumentOpened(_ message: String) {
        if project.audio != nil && audioURL == nil {
            showToast("\(message)，但缺少音频。可在「媒体管理」重连音源，或使用含音频的工程包。", error: true)
        } else { showToast(message) }
    }

    func importDocument(from url: URL) {
        do {
            var p = try ProjectStore.load(url: url)
            if p.name.isEmpty { p.name = url.deletingPathExtension().lastPathComponent }
            guard createDocument(p) else { return }
            showDocumentOpened("已导入 \(documentName)")
        } catch {
            showToast("打开失败：\(error.localizedDescription)", error: true)
        }
    }

    func deleteDocument(id: String) {
        let library = ProjectStore.library
        do {
            guard id == docID else {
                try library.delete(id: id)
                removeChatTasks(id)
                return
            }
            guard !isRecording else {
                showToast("请先结束录音，再删除工程。", error: true)
                return
            }
            // Prepare a replacement first. Do not use openDocument(), which
            // would flush the just-deleted document and bring it back to life.
            var replacement: (Project, DocumentLibrary.Handle)?
            for entry in library.list() where entry.id != id {
                if let next = try? library.open(id: entry.id) { replacement = next; break }
            }
            let created = replacement == nil
            let next = replacement ?? {
                let demo = SampleProject.blank()
                return (demo, DocumentLibrary.draft(name: demo.name))
            }()
            if created { try library.save(next.0, to: next.1) }
            do {
                try library.delete(id: id, matching: documentHandle)
            } catch {
                if created { try? library.delete(id: next.1.id, matching: next.1) }
                throw error
            }
            removeChatTasks(id)
            activateDocument(next.0, handle: next.1)
        } catch {
            showToast("删除失败：\(error.localizedDescription)", error: true)
        }
    }

    func duplicateDocument(id: String) {
        do {
            var copy = id == docID ? project : try ProjectStore.library.open(id: id).0
            copy.name = (copy.name.isEmpty ? id : copy.name) + " 副本"
            if createDocument(copy) { showDocumentOpened("已创建 \(copy.name)") }
        } catch {
            showToast("复制失败：\(error.localizedDescription)", error: true)
        }
    }

    func renameCurrentDocument(_ name: String) {
        guard let current = documentHandle else { return }
        parkChatForDocumentChange()
        do {
            let (p, renamed) = try ProjectStore.library.rename(current, project: project, to: name)
            cancelPendingAutosave()
            project = p
            documentName = p.name
            documentHandle = renamed
            docID = renamed.id
            rebindChatTasks(from:current.id,removeOriginal:true)
            lastDocID = renamed.id
            documentSavePending = false
            if autoSyncCloud { _ = saveCurrentDocument() }
        } catch {
            showToast("重命名失败：\(error.localizedDescription)", error: true)
        }
    }

    // MARK: - Ordered autosave

    private func cancelPendingAutosave() {
        autosaveWork?.cancel()
        autosaveWork = nil
    }

    func scheduleDocumentAutosave() {
        cancelPendingAutosave()
        documentSavePending = true
        guard let handle = documentHandle else { return }
        let expectedRevision = revision
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.documentHandle === handle, self.revision == expectedRevision else { return }
            ProjectStore.library.enqueueSave(self.project, to: handle) { [weak self] result in
                guard let self, self.documentHandle === handle, self.revision == expectedRevision,
                      self.autosaveWork != nil else { return }
                self.autosaveWork = nil
                switch result {
                case .success(let bytes):
                    self.documentSavePending = false
                    if self.autoSyncCloud { self.queueCloudCopy(bytes, id: handle.id) }
                case .failure(let error):
                    self.reportSaveFailure(error)
                }
            }
        }
        autosaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    @discardableResult
    func flushDocumentIfNeeded() -> Bool {
        parkChatForDocumentChange()
        return !documentSavePending || saveCurrentDocument()
    }

    @discardableResult
    func saveCurrentDocument() -> Bool {
        guard let handle = documentHandle else { return false }
        cancelPendingAutosave()
        do {
            let data = try ProjectStore.library.save(project, to: handle)
            documentSavePending = false
            lastDocID = handle.id
            if autoSyncCloud { queueCloudCopy(data, id: handle.id) }
            return true
        } catch {
            reportSaveFailure(error)
            return false
        }
    }

    private func reportSaveFailure(_ error: Error) {
        documentSavePending = true
        if let problem = error as? DocumentLibrary.LibraryError, case .conflict = problem {
            // Another window committed first. Retain both edits under different
            // identities, without silently overwriting it or blocking future saves.
            var fork = project
            fork.name += " 冲突副本"
            let handle = DocumentLibrary.draft(name: fork.name)
            do {
                try ProjectStore.library.save(fork, to: handle)
                project = fork
                documentHandle = handle
                let previousID = docID
                docID = handle.id
                if let previousID { rebindChatTasks(from:previousID,removeOriginal:false) }
                lastDocID = handle.id
                documentName = fork.name
                documentSavePending = false
                showToast("原工程已在别处更改，当前编辑已另存为「\(fork.name)」。", error: true)
                return
            } catch {
                showToast("冲突副本保存失败：\(error.localizedDescription)", error: true)
                return
            }
        }
        showToast("保存失败：\(error.localizedDescription)", error: true)
    }

    // MARK: - Single-image auto rig

    func autoRigImage() {
        guard case .layer(let id) = selection, let l = project.layer(id), l.kind == .image else { showToast("先选中一个图像图层", error: true); return }
        guard let aid = l.assetID, let asset = project.assets.first(where: { $0.id == aid }), let image = VectorRasterizer.image(fromBase64: asset.pngBase64) else { return }
        let masks = MaskProvider.instanceMasks(image)
        guard !masks.isEmpty else { showToast("读不到这张图的透明通道或主体", error: true); return }
        var next = project
        let ids: [UUID]
        if masks.count > 1 {
            do { ids = try MaskProvider.instances(image,masks:masks,for:l).split(l,in:&next) }
            catch { showToast(error.localizedDescription,error:true); return }
        } else {
            guard let plan = MaskAnalyzer.analyze(masks[0].downsampled()) else {
                showToast("没有识别到可绑定的主体，原图未改动。",error:true); return
            }
            _ = MaskAnalyzer.rig(plan,layer:l,into:&next,rootName:project.bones.isEmpty ? "hips" : "auto_\(project.bones.count)")
            ids = []
        }
        let boneCount = next.bones.count - project.bones.count
        let roles = max(1,ids.count)
        mutate(label:"单图自动绑骨") { $0 = next }
        if let first = ids.first { selection = .layer(first) }
        else if let last = project.bones.last { selection = .bone(last.id) }
        let result = "已绑定 \(roles) 个角色 · \(boneCount) 根骨骼，请核对肢体和权重。"
        DiagLog.note("绑骨",result)
        showToast(result)
    }

    func setTear(_ bone: Bone, _ distance: Double) {
        mutate { p in
            guard let i = p.boneIndex(bone.id), var d = p.bones[i].dynamics else { return }
            d.tearDistance = max(0, distance)
            if distance > 0 { d.torn = false; if d.clothCoupling == 0 { d.clothCoupling = 1 } }
            p.bones[i].dynamics = d
        }
    }

    // MARK: - Pack (.animuse-pack) & iCloud

    var audioURL: URL? {
        project.audio.flatMap { ProjectStore.audioURL(fileName: $0.fileName) }
    }

    func exportPack() {
        do {
            let url = try ProjectStore.savePackCopy(project, audioURL: audioURL, suggestedName: documentName)
            exportResult = url
            let note = project.audioArrangement != nil ? "（含混音源文件）" : (project.audio == nil ? "" : "（含音频）")
            showToast("已打包 \(url.lastPathComponent)\(note)")
        } catch {
            showToast("打包失败：\(error.localizedDescription)", error: true)
        }
    }

    func importPack(from url: URL) {
        var stagedAudio: [URL] = []
        defer { for file in stagedAudio { try? FileManager.default.removeItem(at: file) } }
        do {
            let pack = try ProjectPack.stageAudio(ProjectStore.externalData(at: url), in: ProjectStore.audioDirectory)
            stagedAudio = pack.files
            var candidate = pack.project
            if candidate.name.isEmpty { candidate.name = url.deletingPathExtension().lastPathComponent }
            guard createDocument(candidate) else { return }
            stagedAudio.removeAll()
            showDocumentOpened("已导入工程包 \(documentName)")
        } catch {
            showToast("工程包导入失败：\(error.localizedDescription)", error: true)
        }
    }

    private func queueCloudCopy(_ bytes: Data, id: String, notifySuccess: Bool = false) {
        guard let directory = ProjectStore.cloudDirectory else {
            if notifySuccess { showToast("已保存到本机，iCloud 暂不可用。", error: true) }
            return
        }
        ProjectStore.enqueueCloudCopy(bytes, id: id, directory: directory) { [weak self] error in
            guard let self else { return }
            if let error {
                self.showToast("已保存在本机，iCloud 写入失败：\(error.localizedDescription)", error: true)
            } else if notifySuccess {
                let suffix = self.docID == id && (self.project.audio != nil || self.project.audioArrangement != nil) ? "（不含音频，请用工程包传输）" : ""
                self.showToast("已写入 iCloud 云盘\(suffix)")
            }
        }
    }

    func uploadToCloud() {
        guard let handle = documentHandle else { return }
        guard ProjectStore.cloudDirectory != nil else {
            showToast("iCloud 不可用（未登录或描述文件没有 iCloud 权限）", error: true)
            return
        }
        cancelPendingAutosave()
        do {
            let data = try ProjectStore.library.save(project, to: handle)
            documentSavePending = false
            queueCloudCopy(data, id: handle.id, notifySuccess: true)
        } catch { reportSaveFailure(error) }
    }

    func downloadFromCloud(_ url: URL) {
        do {
            let p = try ProjectStore.load(url: url)
            guard createDocument(p) else { return }
            showDocumentOpened("已从 iCloud 下载 \(p.name)")
        } catch {
            showToast("iCloud 下载失败：\(error.localizedDescription)", error: true)
        }
    }

    // MARK: - Cloth

    func clothRigSelected(columns: Int = 3, rows: Int = 3, tear: Double = 0) {
        guard case .layer(let id) = selection, let l = project.layer(id), l.isRenderable, l.kind != .particle else { showToast("先选中一个矢量或图像图层", error: true); return }
        let parent = project.bones.first { $0.tags.contains("spine") }?.id ?? project.bones.first?.id
        guard let pid = parent else { showToast("先加一个角色或骨骼", error: true); return }
        mutate { p in
            _ = ClothRigger.makeGrid(layer: l, parent: pid, into: &p, columns: columns, rows: rows, stiffness: 90, damping: 7, wind: 1.5, tearDistance: tear)
            _ = PhysicsBaker.bake(project: &p, fps: p.fps)
        }
        showToast("已生成 \(columns)×\(rows) 布料骨骼并烘焙" + (tear > 0 ? "（可撕裂）" : ""))
    }

    // MARK: - Physics / lipsync options

    func setCollide(_ bone: Bone, _ on: Bool) {
        mutate { p in
            guard let i = p.boneIndex(bone.id), var d = p.bones[i].dynamics else { return }
            d.collide = on
            p.bones[i].dynamics = d
        }
    }

    var lipSyncMode: String {
        get { UserDefaults.standard.string(forKey: "lipsync.mode") ?? "energy" }
        set { UserDefaults.standard.set(newValue, forKey: "lipsync.mode") }
    }

    var lipSyncLanguage: String {
        get { UserDefaults.standard.string(forKey: "lipsync.lang") ?? "zh" }
        set { UserDefaults.standard.set(newValue, forKey: "lipsync.lang") }
    }

    func applyLipsyncPhonemes(url: URL) async throws {
        let locale = PhonemeLipSync.locale(for: lipSyncLanguage)
        guard let mouth = project.layers.first(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) else {
            throw LipSyncError.noMouthLayer
        }
        let epoch = documentEpoch, requestID = audioRequestID
        let clock = project.frameClock, duration = project.duration
        let words = try await PhonemeLipSync.transcribe(url: url, locale: locale)
        guard !Task.isCancelled, documentEpoch == epoch, audioRequestID == requestID,
              audioURL == url, project.frameClock == clock, project.duration == duration,
              let target = project.layers.first(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }),
              target.id == mouth.id, target.anim.switchIndex == mouth.anim.switchIndex,
              target.childIDs == mouth.childIDs else { throw CancellationError() }
        guard !words.isEmpty else { throw LipSyncError.noAudio }
        try applyLipsyncWords(words)
        showToast("音素口型：\(words.count) 个词")
    }

    private func applyLipsyncWords(_ words: [Visemes.Word]) throws {
        var p = project
        guard let i = p.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) else { throw LipSyncError.noMouthLayer }
        let count = max(1, p.layers[i].childIDs.count)
        let keys = Visemes.keys(words: words, clock: p.frameClock, childCount: count, endTime: p.duration)
        guard !keys.isEmpty else { throw LipSyncError.noAudio }
        p.layers[i].anim.switchIndex.keys = keys
        project = p
        changed()
    }
}
