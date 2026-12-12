import SwiftUI
import UniformTypeIdentifiers
import Speech

extension AppModel {
    // MARK: - Multi-document

    var lastDocID: String? {
        get { UserDefaults.standard.string(forKey: "doc.last") }
        set { UserDefaults.standard.set(newValue, forKey: "doc.last") }
    }

    func bootstrapDocument() {
        MaskProvider.install()
        ProjectStore.probeCloudDirectory { [weak self] ok in self?.cloudAvailable = ok }
        ActionApplier.cutoutHandler = { [weak self] target, p in
            guard let self else { return }
            if !target.isEmpty, let l = TargetResolver.layer(target, in: p) { self.selection = .layer(l.id) }
            self.cutoutSelected()
        }
        let wanted = openDocID ?? lastDocID
        if let id = wanted, let p = try? ProjectStore.loadDoc(id: id) {
            docID = id
            project = p
            documentName = p.name
        } else {
            let p = ProjectStore.loadAutosave() ?? SampleProject.make()
            let id = ProjectStore.newDocID(name: p.name)
            docID = id
            project = p
            documentName = p.name
            try? ProjectStore.saveDoc(id: id, project: p)
            lastDocID = id
        }
    }

    func newDocument(_ kind: String) {
        pause()
        DiagLog.note("工程", "新建 \(kind)")
        let p: Project
        switch kind {
        case "robot": p = SampleProject.character(.robot)
        case "cat": p = SampleProject.character(.cat)
        case "blank": p = SampleProject.blank()
        case "blob": p = SampleProject.character(.blob)
        default: p = SampleProject.make()
        }
        let id = ProjectStore.newDocID(name: p.name)
        docID = id
        project = p
        documentName = p.name
        selection = .none
        currentTime = 0
        viewCenter = nil
        viewZoom = 1
        lastReport = nil
        try? ProjectStore.saveDoc(id: id, project: p)
        lastDocID = id
        changed()
        showToast("已新建工程 \(p.name)")
    }

    func openDocument(id: String) {
        do {
            let p = try ProjectStore.loadDoc(id: id)
            DiagLog.note("工程", "打开 \(p.name)")
            pause()
            saveCurrentDocument()
            docID = id
            project = p
            documentName = p.name
            selection = .none
            currentTime = 0
            viewCenter = nil
            viewZoom = 1
            lastReport = nil
            lastDocID = id
            changed()
            waveform = nil
            attachAudioPlayer()
            showToast("已打开 \(p.name)")
        } catch {
            showToast("打开失败：\(error.localizedDescription)", error: true)
        }
    }

    func saveCurrentDocument() {
        guard let id = docID else { return }
        do {
            try ProjectStore.saveDoc(id: id, project: project)
            if autoSyncCloud, let dir = ProjectStore.cloudDirectory {
                try ProjectStore.makeEncoder().encode(project).write(to: dir.appendingPathComponent(id + ".animuse"), options: .atomic)
            }
        } catch {
            showToast("保存失败：\(error.localizedDescription)", error: true)
        }
    }

    func importDocument(from url: URL) {
        do {
            let p = try ProjectStore.load(url: url)
            let id = ProjectStore.newDocID(name: url.deletingPathExtension().lastPathComponent)
            docID = id
            project = p
            documentName = url.deletingPathExtension().lastPathComponent
            selection = .none
            currentTime = 0
            viewCenter = nil
            viewZoom = 1
            lastReport = nil
            try ProjectStore.saveDoc(id: id, project: p)
            lastDocID = id
            changed()
            showToast("已导入 \(documentName)")
        } catch {
            showToast("打开失败：\(error.localizedDescription)", error: true)
        }
    }

    func deleteDocument(id: String) {
        ProjectStore.deleteDoc(id: id)
        if id == docID, let other = ProjectStore.listDocuments().first {
            openDocument(id: other.id)
        } else if ProjectStore.listDocuments().isEmpty {
            newDocument("demo")
        }
    }

    func duplicateDocument(id: String) {
        if let nid = try? ProjectStore.duplicateDoc(id: id) { openDocument(id: nid) }
    }

    func renameCurrentDocument(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let id = docID else { return }
        var p = project
        p.name = trimmed
        project = p
        documentName = trimmed
        if let nid = try? ProjectStore.renameDoc(id: id, to: trimmed) {
            docID = nid
            lastDocID = nid
        } else {
            saveCurrentDocument()
        }
    }

    // MARK: - Single-image auto rig

    func autoRigImage() {
        guard case .layer(let id) = selection, let l = project.layer(id), l.kind == .image else { showToast("先选中一个图像图层", error: true); return }
        guard let aid = l.assetID, let asset = project.assets.first(where: { $0.id == aid }), let image = VectorRasterizer.image(fromBase64: asset.pngBase64) else { return }
        let masks = MaskProvider.instanceMasks(image)
        guard !masks.isEmpty else { showToast("读不到这张图的透明通道或主体", error: true); return }
        let oldID = l.id
        var rigs = 0
        var newIDs: [UUID] = []
        mutate { p in
            if masks.count > 1 {
                for (i, mask) in masks.enumerated() {
                    guard let (cg, rect) = MaskProvider.croppedInstance(image, mask: mask) else { continue }
                    guard let png = UIImage(cgImage: cg).pngData() else { continue }
                    let a = Asset(name: "\(l.name) \(i + 1)", pngBase64: png.base64EncodedString())
                    p.assets.append(a)
                    // Map the crop rect (image pixels, origin bottom-left) into the layer's world bounds.
                    let fw = Double(image.width), fh = Double(image.height)
                    let world = l.bounds
                    let scale = min(world.width / fw, world.height / fh)
                    let ox = world.center.x - fw * scale / 2, oy = world.center.y - fh * scale / 2
                    let x0 = ox + rect.minX * scale, x1 = ox + rect.maxX * scale
                    let y0 = oy + (fh - rect.maxY) * scale, y1 = oy + (fh - rect.minY) * scale
                    let b = Rect(minX: x0, minY: y0, maxX: x1, maxY: y1)
                    let nl = Layer(name: "\(l.name) \(i + 1)", kind: .image, order: l.order + i, assetID: a.id, pivot: b.center, bounds: b, tags: ["character", "instance"])
                    p.layers.append(nl)
                    newIDs.append(nl.id)
                    if let plan = MaskAnalyzer.analyze(mask.downsampled(maxSide: 128)) {
                        rigs += MaskAnalyzer.rig(plan, layer: nl, into: &p, rootName: "hips_\(i + 1)")
                    }
                }
                if let oi = p.layerIndex(oldID) { p.layers[oi].visible = false }
            } else {
                if let plan = MaskAnalyzer.analyze(masks[0].downsampled(maxSide: 128)) {
                    rigs = MaskAnalyzer.rig(plan, layer: l, into: &p, rootName: p.bones.isEmpty ? "hips" : "auto_\(p.bones.count)")
                }
            }
        }
        DiagLog.note("绑骨", masks.count > 1 ? "同图 \(masks.count) 个主体 · 搭了 \(rigs) 套骨架" : (rigs > 0 ? "单图绑骨 · 搭了骨架" : "没认出四肢"))
        ActionApplier.multiRigHandler = { layer, p in
            guard let aid = layer.assetID, let asset = p.assets.first(where: { $0.id == aid }), let img = VectorRasterizer.image(fromBase64: asset.pngBase64) else { return 0 }
            let ms = MaskProvider.instanceMasks(img)
            guard ms.count > 1 else { return 0 }
            var n = 0
            for (i, mask) in ms.enumerated() {
                guard let (cg, rect) = MaskProvider.croppedInstance(img, mask: mask), let png = UIImage(cgImage: cg).pngData() else { continue }
                let a = Asset(name: "\(layer.name) \(i + 1)", pngBase64: png.base64EncodedString())
                p.assets.append(a)
                let fw = Double(img.width), fh = Double(img.height)
                let world = layer.bounds
                let scale = min(world.width / fw, world.height / fh)
                let ox = world.center.x - fw * scale / 2, oy = world.center.y - fh * scale / 2
                let b = Rect(minX: ox + rect.minX * scale, minY: oy + (fh - rect.maxY) * scale, maxX: ox + rect.maxX * scale, maxY: oy + (fh - rect.minY) * scale)
                let nl = Layer(name: "\(layer.name) \(i + 1)", kind: .image, order: layer.order + i, assetID: a.id, pivot: b.center, bounds: b, tags: ["character", "instance"])
                p.layers.append(nl)
                if let plan = MaskAnalyzer.analyze(mask.downsampled(maxSide: 128)) { n += MaskAnalyzer.rig(plan, layer: nl, into: &p, rootName: "hips_\(i + 1)") }
            }
            if let oi = p.layerIndex(layer.id) { p.layers[oi].visible = false }
            return n
        }
        if let first = newIDs.first { selection = .layer(first) } else if let last = project.bones.last { selection = .bone(last.id) }
        showToast(masks.count > 1 ? "识别到 \(masks.count) 个角色，已拆分并各搭骨架（\(rigs) 骨）" : "已识别肢体并搭好 \(rigs) 根骨骼")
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
        guard let a = project.audio else { return nil }
        let u = ProjectStore.audioDirectory.appendingPathComponent(a.fileName)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    func exportPack() {
        do {
            let url = try ProjectStore.savePackCopy(project, audioURL: audioURL, suggestedName: documentName)
            exportResult = url
            showToast("已打包 \(url.lastPathComponent)（含音频）")
        } catch {
            showToast("打包失败：\(error.localizedDescription)", error: true)
        }
    }

    func importPack(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let (p, audio, audioName) = try ProjectPack.load(try Data(contentsOf: url))
            var project = p
            if let audio, let name = audioName {
                let stored = "\(UUID().uuidString).\(name.split(separator: ".").last ?? "m4a")"
                let dest = ProjectStore.audioDirectory.appendingPathComponent(stored)
                try audio.write(to: dest)
                if project.audio != nil { project.audio?.fileName = stored }
                else { project.audio = AudioTrack(fileName: stored, displayName: name, duration: 0) }
            }
            let id = ProjectStore.newDocID(name: url.deletingPathExtension().lastPathComponent)
            docID = id
            self.project = project
            documentName = url.deletingPathExtension().lastPathComponent
            selection = .none
            currentTime = 0
            viewCenter = nil
            viewZoom = 1
            lastReport = nil
            try ProjectStore.saveDoc(id: id, project: project)
            lastDocID = id
            changed()
            waveform = nil
            attachAudioPlayer()
            showToast("已导入工程包 \(documentName)")
        } catch {
            showToast("工程包导入失败：\(error.localizedDescription)", error: true)
        }
    }

    func uploadToCloud() {
        guard let dir = ProjectStore.cloudDirectory else { showToast("iCloud 不可用（未登录或描述文件没有 iCloud 权限）", error: true); return }
        let id = docID ?? ProjectStore.newDocID(name: project.name)
        docID = id
        documentName = project.name
        do {
            try ProjectStore.makeEncoder().encode(project).write(to: dir.appendingPathComponent(id + ".animuse"), options: .atomic)
            lastDocID = id
            saveCurrentDocument()
            showToast("已上传到 iCloud：\(project.name)")
        } catch {
            showToast("iCloud 上传失败：\(error.localizedDescription)", error: true)
        }
    }

    func downloadFromCloud(_ url: URL) {
        do {
            let p = try JSONDecoder().decode(Project.self, from: Data(contentsOf: url))
            let id = ProjectStore.newDocID(name: p.name)
            docID = id
            project = p
            documentName = p.name
            selection = .none
            currentTime = 0
            lastReport = nil
            try ProjectStore.saveDoc(id: id, project: p)
            lastDocID = id
            changed()
            showToast("已从 iCloud 下载 \(p.name)")
        } catch {
            showToast("iCloud 下载失败：\(error.localizedDescription)", error: true)
        }
    }

    // MARK: - Cloth & templates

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

    func newDocumentFromTemplate(_ id: String) {
        var p = Project()
        guard SceneTemplates.instantiate(id, into: &p) else { return }
        pause()
        let did = ProjectStore.newDocID(name: p.name)
        docID = did
        project = p
        documentName = p.name
        selection = .none
        currentTime = 0
        viewCenter = nil
        viewZoom = 1
        lastReport = nil
        try? ProjectStore.saveDoc(id: did, project: p)
        lastDocID = did
        changed()
        attachAudioPlayer()
        showToast("已从模板新建 \(p.name)")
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
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw LipSyncError.cannotOpen
        }
        let words = try await PhonemeLipSync.transcribe(url: url, locale: locale)
        guard !words.isEmpty else { throw LipSyncError.noAudio }
        try applyLipsyncWords(words)
        showToast("音素口型：\(words.count) 个词")
    }

    private func applyLipsyncWords(_ words: [Visemes.Word]) throws {
        var p = project
        guard let i = p.layers.firstIndex(where: { $0.kind == .switchLayer && $0.tags.contains("mouth") }) else { throw LipSyncError.noMouthLayer }
        let count = max(1, p.layers[i].childIDs.count)
        let keys = Visemes.keys(words: words, fps: p.fps, childCount: count, endTime: p.duration)
        p.layers[i].anim.switchIndex.clear()
        for k in keys { p.layers[i].anim.switchIndex.setKey(time: k.time, value: k.value, easing: .linear) }
        project = p
        changed()
    }
}
