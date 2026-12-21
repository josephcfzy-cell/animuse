import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

extension AppModel {
    // MARK: - IK targets

    /// Creates an IK handle bone at the tip of `bone` and makes the chain aim at it; dragging the handle moves the chain.
    func makeIKTarget(for bone: Bone) {
        guard let parent = bone.parentID, bone.ikTargetID == nil, !bone.isIKTarget, bone.parentCuts == nil,
              !project.chainOwnsRotation(bone.id), !project.chainOwnsRotation(parent) else {
            showToast(IKChainError.conflict.localizedDescription, error: true)
            return
        }
        mutate(label: "创建 IK 目标") { p in
            guard let i = p.boneIndex(bone.id), bone.parentID != nil else { return }
            let tip = Pose(project: p, time: currentTime).boneTail(bone)
            var target = Bone(name: bone.name + "_ik", parentID: nil, head: tip, length: 18, restAngle: -90, colorHex: "#FF2D55", tags: ["ik", "target"])
            target.isIKTarget = true
            p.bones.append(target)
            p.bones[i].ikTargetID = target.id
        }
        if let last = project.bones.last { selection = .bone(last.id) }
        showToast("已创建 IK 手柄：拖动它带动整条链")
    }

    func clearIKTarget(for bone: Bone) {
        if bone.ikChain != nil {
            do { try applyChainEdit(.detach(tip: bone.id)) }
            catch { showToast(error.localizedDescription, error: true) }
            return
        }
        mutate(label: "移除 IK 目标") { p in
            guard let i = p.boneIndex(bone.id), let tid = p.bones[i].ikTargetID else { return }
            p.bones[i].ikTargetID = nil
            // A handle may also be a keyed target on another chain.
            guard !p.bones.contains(where: { $0.ikHandles.contains(tid) || $0.parentID == tid }),
                  p.bone(tid)?.anim.isEmpty == true,
                  !p.layers.contains(where: { $0.boundBoneIDs.contains(tid) }) else { return }
            p.removeBone(tid)
        }
    }

    // MARK: - Blend / mask / text

    func setBlend(_ mode: BlendMode?) {
        guard case .layer(let id) = selection else { return }
        if project.layer(id)?.kind == .group {
            setGroupComposite(id:id,isolated:true,blend:mode ?? .normal)
            return
        }
        mutate(label: "混合模式") { p in if let i = p.layerIndex(id) { p.layers[i].blendMode = mode } }
    }

    func setMask(_ maskID: UUID?) {
        guard case .layer(let id) = selection, project.layer(id)?.jointPatch == nil else { return }
        guard !project.linkedSceneList.contains(where: { $0.layers.values.contains(id) }) else {
            showToast(MaskStackEdit.Problem.owner.localizedDescription,error:true); return
        }
        if let kind = project.layer(id)?.kind, kind == .group || kind == .particle {
            var draft = project
            do {
                let edit:MaskStackEdit.Edit = maskID.map { .set(target:id,entries:[MaskStencil(source:$0)]) } ?? .clear(target:id)
                try MaskStackEdit.apply(edit,in:&draft)
                mutate(label:kind == .group ? "组蒙版" : "粒子蒙版",coalesce:0) { $0 = draft }
            } catch { showToast(error.localizedDescription,error:true) }
            return
        }
        if let key = maskID {
            guard key != id, let mask = project.layer(key), mask.isRenderable, mask.kind != .particle, !(mask.kind == .text && mask.hasCurvers),
                  mask.jointPatch == nil, mask.maskLayerID == nil,
                  !(mask.kind == .image && (mask.hasCurvers || mask.boundBoneIDs.count > 1)),
                  !project.layers.contains(where: { $0.maskStencils.contains(where: { $0.source == id }) }) else {
                showToast("请选择未被遮罩的独立绘图、文字或未变形位图。",error:true)
                return
            }
        }
        var draft = project
        guard let i = draft.layerIndex(id) else { return }
        draft.layers[i].maskLayerID = maskID
        do { try GroupCompositeEdit.validate(draft) }
        catch { showToast(error.localizedDescription,error:true); return }
        mutate(label: "图层蒙版") { $0 = draft }
    }

    func setTextStyle(tracking: Double? = nil, strokeWidth: Double? = nil, boxWidth: Double? = nil, bold: Bool? = nil, alignment: String? = nil, italic: Bool? = nil, fontFamily: String? = nil) {
        guard case .layer(let id) = selection, var spec = project.layer(id)?.text else { return }
        if let t = tracking { spec.tracking = t }
        if let w = strokeWidth { spec.strokeWidth = w }
        if let b = boxWidth {
            if b != 0 && project.layer(id)?.pathFollow?.bend == true {
                showToast("沿路径弯曲只支持单行字幕。请先改为随切线。", error: true)
                return
            }
            spec.boxWidth = b
        }
        if let b = bold { spec.bold = b }
        if let a = alignment { spec.alignment = a }
        if let i = italic { spec.italic = i }
        if let f = fontFamily { spec.fontFamily = String(f.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }
        mutate(label: "文字样式") { p in
            guard let i = p.layerIndex(id) else { return }
            p.layers[i].text = spec
            let b = TextFactory.estimateBounds(text: spec.text, fontSize: spec.fontSize, boxWidth: spec.boxWidth)
            p.layers[i].bounds = Rect(center: p.layers[i].pivot, size: b.size)
        }
    }

    // MARK: - Assets

    func replaceAsset(_ asset: Asset, withImage data: Data) {
        guard let img = UIImage(data: data) else { showToast("不是图片", error: true); return }
        let prepared = img.normalized(maxSide: 2048)
        guard let cg = prepared.cgImage, let png = Exporter.pngData(cg) else { return }
        let stamp = PortableMediaFiles.imported(data)
        mutate(label: "替换素材") { p in
            PortableMedia.sourceEdited(asset.id, in: &p, replacement: stamp)
            if let i = p.assets.firstIndex(where: { $0.id == asset.id }) { p.assets[i].pngBase64 = png.base64EncodedString() }
        }
        showToast("已替换素材")
    }

    func compressAsset(_ asset: Asset) {
        guard let img = VectorRasterizer.image(fromBase64: asset.pngBase64) else { return }
        let prepared = UIImage(cgImage: img).normalized(maxSide: 1400)
        guard let cg = prepared.cgImage, let png = Exporter.pngData(cg), png.count < Data(base64Encoded: asset.pngBase64)?.count ?? 0 else { showToast("已经很小了"); return }
        mutate(label: "压缩素材") { p in
            PortableMedia.sourceEdited(asset.id, in: &p)
            if let i = p.assets.firstIndex(where: { $0.id == asset.id }) { p.assets[i].pngBase64 = png.base64EncodedString() }
        }
        showToast(String(format: "已压缩到 %.0f KB", Double(png.count) / 1024))
    }

    func deleteUnusedAssets() {
        let used = Set(project.layers.compactMap { $0.assetID })
        mutate(label: "清理素材") { p in p.assets.removeAll { !used.contains($0.id) } }
        showToast("已清理未使用的素材")
    }

    func assetUsage(_ asset: Asset) -> Int { project.layers.filter { $0.assetID == asset.id }.count }

    // MARK: - AI presets for weights / curves

    func runToolPrompt(_ prompt: String) {
        let plan = BuiltInPlanner.plan(prompt: prompt, layerNames: project.layers.map { $0.name })
        guard !plan.actions.isEmpty else { showToast("没有识别到指令", error: true); return }
        lastReport = ActionApplier.apply(plan, to: &project, at: currentTime)
        changed()
        showToast("✓ \(lastReport?.summary ?? "")")
    }

    // MARK: - Reference video → image sequence

    func importVideoFrames(from url: URL, everyNth: Int, maxFrames: Int) {
        let epoch = documentEpoch, rate = project.fps, baseClock = project.frameClock
        Task.detached(priority: .userInitiated) { [weak self] in
            let didAccess = url.startAccessingSecurityScopedResource()
            defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
            let sourceVersion = try? PortableMediaFiles.version(of: url)
            let asset = AVURLAsset(url:url,options:[
                AVURLAssetReferenceRestrictionsKey:NSNumber(value:AVAssetReferenceRestrictions.forbidAll.rawValue)])
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 900, height: 900)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let duration = (try? await asset.load(.duration))?.seconds ?? 0
            guard let clock = ReferenceVideoClock(duration: duration, fps: rate, hold: everyNth, limit: maxFrames, denominator:baseClock.denominator) else {
                await MainActor.run {
                    guard let self, self.documentEpoch == epoch else { return }
                    self.showToast("视频时长或抽帧设置无效", error: true)
                }
                return
            }
            var frames: [ImageSequence.Frame] = []
            var dataSize = 0
            for i in 0..<clock.count {
                if Task.isCancelled { return }
                let stamp = CMTime(value: Int64(i * clock.hold * baseClock.denominator), timescale: CMTimeScale(baseClock.numerator))
                guard let cg = try? await generator.image(at: stamp).image,
                      let png = Exporter.pngData(cg) else {
                    // Skipping a bad frame would shift every following exposure
                    // and silently desynchronise an overlay from the reference.
                    await MainActor.run {
                        guard let self, self.documentEpoch == epoch else { return }
                        self.showToast("第 \(i + 1) 张抽帧失败。为避免错位，未导入。", error: true)
                    }
                    return
                }
                let encoded = png.base64EncodedString()
                dataSize += encoded.utf8.count
                guard dataSize <= 192 * 1024 * 1024 else {
                    await MainActor.run {
                        guard let self, self.documentEpoch == epoch else { return }
                        self.showToast("抽帧数据过大，请先裁短视频。未导入。", error: true)
                    }
                    return
                }
                frames.append(ImageSequence.Frame(name: String(format: "ref_%03d", i), pngBase64: encoded,
                                                  width: Double(cg.width), height: Double(cg.height)))
            }
            let identity = PortableMediaFiles.imported(url)
            let stable = sourceVersion == (try? PortableMediaFiles.version(of: url))
            let captured = frames
            await MainActor.run {
                guard let self, self.documentEpoch == epoch, !Task.isCancelled else { return }
                guard self.project.frameClock == baseClock else {
                    self.showToast("工程帧率已变更，请重新导入。", error: true)
                    return
                }
                var candidate = self.project
                guard let sequence = ImageSequence.build(project: &candidate, frames: captured, fps: rate,
                                                         hold: clock.hold, name: "reference") else {
                    self.showToast("序列未能创建。", error: true)
                    return
                }
                guard stable, (try? PortableMedia.identifyVideo(sequence.id, in: &candidate, fps: rate,
                            hold: clock.hold, stamp: identity)) != nil else {
                    self.showToast("来源在抽帧时变化，未导入。", error: true)
                    return
                }
                self.mutate(label: "导入参考视频") { $0 = candidate }
                self.selection = .layer(sequence.id)
                self.showToast((clock.truncated ? "已截取前 " : "已抽取 ") + "\(captured.count) 张作参考 · 不含原声")
            }
        }
    }
}
