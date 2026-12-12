import SwiftUI
import AVFoundation

extension AppModel {
    // MARK: - Content creation

    func addText(_ text: String, fontSize: Double = 120, colorHex: String = "#FFFFFF") {
        var a = ActionSpec()
        a.preset = "text"; a.text = text; a.size = fontSize; a.color = colorHex
        a.y = project.canvasHeight * 0.22
        a.duration = 0.8
        _ = ActionApplier.applyScene(a, project: &project, at: currentTime)
        if let l = project.layers.last(where: { $0.kind == .text }) { selection = .layer(l.id) }
        changed()
        showToast("已添加文字")
    }

    func addProp(_ shape: String, colorHex: String = "#FFD60A") {
        var a = ActionSpec()
        a.preset = "prop"; a.shape = shape; a.color = colorHex; a.duration = 1.5
        _ = ActionApplier.applyScene(a, project: &project, at: currentTime)
        if let l = project.layers.last(where: { $0.tags.contains("prop") }) { selection = .layer(l.id) }
        changed()
        showToast("已添加道具 \(PropFactory.labels[PropFactory.normalized(shape)] ?? shape)")
    }

    func addParticles(_ kind: String) {
        var a = ActionSpec()
        a.preset = "particles"; a.shape = kind
        _ = ActionApplier.applyScene(a, project: &project, at: currentTime)
        changed()
        showToast("已添加粒子 \(kind)")
    }

    func addSVGLayer(svg: String, size: Double = 400, colorHex: String = "#FF9F0A") {
        var a = ActionSpec()
        a.preset = "svg"; a.svg = svg; a.size = size; a.color = colorHex; a.hint = "static"
        if case .bone(let id) = selection, let b = project.bone(id) { a.target = b.name }
        let r = ActionApplier.applyScene(a, project: &project, at: currentTime)
        if let l = project.layers.last(where: { $0.tags.contains("svg") }) { selection = .layer(l.id) }
        changed()
        showToast(r != nil ? "已导入 SVG" : "SVG 解析失败", error: r == nil)
    }

    // MARK: - Layer look

    func editEffects(_ edit: @escaping (inout LayerEffects) -> Void) {
        guard case .layer(let id) = selection else { return }
        mutate { p in
            guard let i = p.layerIndex(id) else { return }
            var e = p.layers[i].effectSettings
            edit(&e)
            p.layers[i].effects = e.isActive ? e : nil
        }
    }

    func setTextContent(_ text: String) {
        guard case .layer(let id) = selection, let l = project.layer(id), let spec = l.text, !text.isEmpty else { return }
        mutate { p in
            guard let i = p.layerIndex(id) else { return }
            var s = spec
            s.text = text
            p.layers[i].text = s
            let b = TextFactory.estimateBounds(text: text, fontSize: s.fontSize)
            p.layers[i].bounds = Rect(center: p.layers[i].pivot, size: b.size)
        }
    }

    func setParticleCount(_ n: Int) {
        guard case .layer(let id) = selection, var ps = project.layer(id)?.particle else { return }
        ps.count = max(1, min(160, n))
        mutate { p in if let i = p.layerIndex(id) { p.layers[i].particle = ps } }
    }

    func setBackgroundGradient(_ g: Gradient?) {
        mutate { p in
            p.backgroundGradient = g
            if g != nil { p.transparentBackground = false }
        }
    }

    // MARK: - Rig intelligence

    func toggleDynamics(_ bone: Bone) {
        mutate { p in
            guard let i = p.boneIndex(bone.id) else { return }
            p.bones[i].dynamics = p.bones[i].dynamics == nil ? BoneDynamics() : nil
        }
    }

    func setStiffness(_ bone: Bone, _ value: Double) {
        mutate { p in
            guard let i = p.boneIndex(bone.id), var d = p.bones[i].dynamics else { return }
            d.stiffness = value
            p.bones[i].dynamics = d
        }
    }

    /// Baking a cloth rig can take a few hundred ms – run it off the main thread and swap the result back.
    func bakePhysics() {
        guard !baking else { return }
        baking = true
        var snapshot = project
        let fps = project.fps
        Task.detached(priority: .userInitiated) { [weak self] in
            let n = PhysicsBaker.bake(project: &snapshot, fps: fps)
            await MainActor.run {
                guard let self else { return }
                self.baking = false
                DiagLog.note("物理", n > 0 ? "烘焙了 \(n) 根骨骼" : "没有启用动力学的骨骼")
                // Only adopt if the project was not edited meanwhile (same bones/layers identity).
                if snapshot.bones.map(\.id) == self.project.bones.map(\.id) && snapshot.layers.map(\.id) == self.project.layers.map(\.id) {
                    for i in self.project.bones.indices {
                        if let j = snapshot.boneIndex(self.project.bones[i].id) { self.project.bones[i].anim = snapshot.bones[j].anim; self.project.bones[i].dynamics = snapshot.bones[j].dynamics }
                    }
                    self.changed()
                }
                self.showToast(n > 0 ? "已烘焙 \(n) 根骨骼的弹簧物理" : "没有启用动力学的骨骼（在骨骼面板里打开）", error: n == 0)
            }
        }
    }

    var dynamicsBoneCount: Int { project.bones.filter { $0.dynamics != nil }.count }

    func deleteSmartBone(_ id: UUID) {
        mutate { p in p.smartBones = p.smartBoneList.filter { $0.id != id } }
    }

    func autoBindSelected() {
        guard case .layer(let id) = selection else { showToast("先选中一个图层", error: true); return }
        let n = ActionApplier.autoBind(project: &project, layerID: id)
        changed()
        showToast(n > 0 ? "已自动绑定 \(n) 根骨骼" : "附近没有可绑定的骨骼", error: n == 0)
    }

    // MARK: - Action library

    func saveAction(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        mutate { p in
            let clip = ActionLibrary.save(p, name: trimmed, from: 0, to: p.duration)
            p.actions = p.actionList.filter { $0.name != trimmed } + [clip]
        }
        showToast("已保存动作「\(trimmed)」(\(String(format: "%.1f", project.duration))s)")
    }

    func applyAction(named name: String) {
        guard let clip = project.actionList.first(where: { $0.name == name }) else { return }
        mutate { p in ActionLibrary.apply(clip, to: &p, at: currentTime) }
        showToast("已在 \(String(format: "%.2f", currentTime))s 应用「\(name)」")
    }

    func deleteAction(named name: String) {
        mutate { p in p.actions = p.actionList.filter { $0.name != name } }
    }

    func cycleAll(times: Int) {
        mutate { p in _ = ActionLibrary.cycle(&p, from: 0, to: p.duration, times: max(1, times)) }
        showToast("已循环 \(times) 遍")
    }

    // MARK: - Audio playback & waveform

    func attachAudioPlayer() {
        audioPlayer?.stop()
        audioPlayer = nil
        guard let audio = project.audio else { waveform = nil; return }
        let url = ProjectStore.audioDirectory.appendingPathComponent(audio.fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        audioPlayer = try? AVAudioPlayer(contentsOf: url)
        audioPlayer?.prepareToPlay()
        if waveform == nil {
            let duration = audio.duration
            Task.detached(priority: .utility) { [weak self] in
                let w = LipSync.waveform(url: url, buckets: 240, duration: duration)
                await MainActor.run { self?.waveform = w }
            }
        }
    }

    func startAudioPlayback() {
        guard let player = audioPlayer, let audio = project.audio else { return }
        player.currentTime = min(player.duration, max(0, currentTime))
        if currentTime < player.duration - 0.05 { player.play() }
    }

    func stopAudioPlayback() {
        audioPlayer?.stop()
    }
}
