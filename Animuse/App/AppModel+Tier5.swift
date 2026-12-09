import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

extension AppModel {
    // MARK: - IK targets

    /// Creates an IK handle bone at the tip of `bone` and makes the chain aim at it; dragging the handle moves the chain.
    func makeIKTarget(for bone: Bone) {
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
        mutate(label: "移除 IK 目标") { p in
            guard let i = p.boneIndex(bone.id), let tid = p.bones[i].ikTargetID else { return }
            p.bones[i].ikTargetID = nil
            p.bones.removeAll { $0.id == tid }
            for j in p.bones.indices where p.bones[j].ikTargetID == tid { p.bones[j].ikTargetID = nil }
        }
    }

    // MARK: - Blend / mask / text

    func setBlend(_ mode: BlendMode?) {
        guard case .layer(let id) = selection else { return }
        mutate(label: "混合模式") { p in if let i = p.layerIndex(id) { p.layers[i].blendMode = mode } }
    }

    func setMask(_ maskID: UUID?) {
        guard case .layer(let id) = selection else { return }
        mutate(label: "图层蒙版") { p in if let i = p.layerIndex(id) { p.layers[i].maskLayerID = maskID } }
    }

    func setTextStyle(tracking: Double? = nil, strokeWidth: Double? = nil, boxWidth: Double? = nil, bold: Bool? = nil, alignment: String? = nil) {
        guard case .layer(let id) = selection, var spec = project.layer(id)?.text else { return }
        if let t = tracking { spec.tracking = t }
        if let w = strokeWidth { spec.strokeWidth = w }
        if let b = boxWidth { spec.boxWidth = b }
        if let b = bold { spec.bold = b }
        if let a = alignment { spec.alignment = a }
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
        mutate(label: "替换素材") { p in
            if let i = p.assets.firstIndex(where: { $0.id == asset.id }) { p.assets[i].pngBase64 = png.base64EncodedString() }
        }
        showToast("已替换素材")
    }

    func compressAsset(_ asset: Asset) {
        guard let img = VectorRasterizer.image(fromBase64: asset.pngBase64) else { return }
        let prepared = UIImage(cgImage: img).normalized(maxSide: 1400)
        guard let cg = prepared.cgImage, let png = Exporter.pngData(cg), png.count < Data(base64Encoded: asset.pngBase64)?.count ?? 0 else { showToast("已经很小了"); return }
        mutate(label: "压缩素材") { p in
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
        Task.detached(priority: .userInitiated) { [weak self] in
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 900, height: 900)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
            let duration = (try? await asset.load(.duration))?.seconds ?? 0
            guard duration > 0 else { await MainActor.run { self?.showToast("视频没有时长", error: true) }; return }
            let fps = 30.0 / Double(max(1, everyNth))
            let count = min(maxFrames, max(1, Int(duration * fps)))
            var frames: [ImageSequence.Frame] = []
            for i in 0..<count {
                let t = Double(i) / fps
                guard let cg = try? generator.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) else { continue }
                let img = UIImage(cgImage: cg).normalized(maxSide: 900)
                guard let cg2 = img.cgImage, let png = Exporter.pngData(cg2) else { continue }
                frames.append(ImageSequence.Frame(name: String(format: "ref_%03d", i), pngBase64: png.base64EncodedString(), width: Double(img.size.width), height: Double(img.size.height)))
            }
            await MainActor.run {
                guard let self else { return }
                guard !frames.isEmpty else { self.showToast("没有抽到帧", error: true); return }
                self.mutate(label: "导入参考视频") { p in _ = ImageSequence.build(project: &p, frames: frames, fps: p.fps, hold: max(1, everyNth), name: "reference") }
                if let sw = self.project.layers.last(where: { $0.kind == .switchLayer && $0.tags.contains("sequence") }) { self.selection = .layer(sw.id) }
                self.showToast("已抽取 \(frames.count) 帧作参考")
            }
        }
    }
}
