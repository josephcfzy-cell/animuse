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

    /// The controls and the director agree on absolute, zero-based frame indices,
    /// even when playback was stopped between frames or at the end of a clip.
    var effectEditTime:Double {
        let n = max(1,project.frameClock.count(seconds:project.duration) ?? 1)
        let f = Int(exactly:floor(currentTime*project.frameRate + 1e-7)) ?? 0
        return project.frameClock.seconds(min(n-1,max(0,f)))
    }

    func editEffects(_ edit: (inout LayerEffects) -> Void) {
        guard case .layer(let id) = selection else { return }
        let t = effectEditTime
        var draft = project
        do {
            try draft.changeLayerEffect(id,at:t) { try $0.edit(at:t,edit) }
            guard draft != project else { return }
            pause()
            mutate(label:"调整图层效果") { $0 = draft }
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func recordEffect(_ slot:LayerEffects.Slot,mode:LayerEffects.Segment,remove:Bool = false) {
        guard case .layer(let id) = selection else { return }
        let t = effectEditTime
        var draft = project
        do {
            try draft.changeLayerEffect(id,at:t) { effects in
                let key = effects.sampled(at:t).state(slot,at:t,mode:mode)
                try effects.put(key,remove:remove)
            }
            guard draft != project else { return }
            pause()
            mutate(label:(remove ? "删除" : "记录") + slot.label + "键",coalesce:0) { $0 = draft }
            scrub(to:t)
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func setTextContent(_ text: String) {
        guard case .layer(let id) = selection, let l = project.layer(id), let spec = l.text, !text.isEmpty else { return }
        if l.pathFollow?.bend == true && (text.count > 2048 || text.contains(where: \.isNewline)) {
            showToast("弯曲路径字幕支持最多 2048 个字符的单行文字。", error: true)
            return
        }
        mutate { p in
            guard let i = p.layerIndex(id) else { return }
            var s = spec
            s.text = text
            p.layers[i].text = s
            let b = TextFactory.estimateBounds(text: text, fontSize: s.fontSize)
            p.layers[i].bounds = Rect(center: p.layers[i].pivot, size: b.size)
        }
    }

    func setSwitchChildInterpolation(_ id:UUID, enabled:Bool) {
        do {
            var draft = project
            try VectorSwitchInterpolation.set(id,enabled:enabled,in:&draft)
            try ProjectFile.validate(draft)
            pause()
            mutate(label: enabled ? "启用子画稿补间" : "使用逐帧保持", coalesce: 0) { $0 = draft }
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func createCurveBank(guide:UUID, artwork:[UUID], recipe:CurveParticles.Recipe) {
        do {
            var draft = project
            let name = try CurveParticles.create(guide:guide,artwork:artwork,recipe:recipe,in:&draft)
            try ProjectFile.validate(draft)
            guard let first = draft.layers.last, first.particle?.curve != nil else { return }
            mutate(label:"曲线粒子",coalesce:0) { $0 = draft }
            selection = .layer(first.id)
            showToast("已创建 \(name) · 原图层未改变")
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func setCurveRecipe(_ id:UUID, recipe:CurveParticles.Recipe) {
        do {
            var draft = project
            try CurveParticles.update(group:id,recipe:recipe,in:&draft)
            try ProjectFile.validate(draft)
            mutate(label:"粒子节拍",coalesce:0) { $0 = draft }
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func setParticleCount(_ n: Int) {
        guard case .layer(let id) = selection, var ps = project.layer(id)?.particle, ps.curve == nil else { return }
        ps.count = max(1, min(160, n))
        updateOrdinaryParticle(ps,layer:id)
    }

    func updateOrdinaryParticle(_ settings:ParticleSettings,layer id:UUID) {
        guard let i = project.layerIndex(id) else { return }
        var draft = project
        draft.layers[i].particle = settings
        if !CompositeMaskGraph.sources(in:draft.layers).isEmpty {
            do { try GroupCompositeEdit.validate(draft) }
            catch { showToast(error.localizedDescription,error:true); return }
        }
        mutate { $0 = draft }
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
        do { try applyActionPlacement(.capture(name: trimmed, from: 0, to: project.duration)) }
        catch { showToast(error.localizedDescription, error: true); return }
        showToast("已保存动作「\(trimmed)」(\(String(format: "%.1f", project.duration))s)")
    }

    func applyAction(named name: String) {
        guard let clip = project.actionList.first(where: { $0.name == name }) else { return }
        do { try applyActionPlacement(.copy(clip: clip.id, at: currentTime)) }
        catch { showToast(error.localizedDescription, error: true); return }
        showToast("已在 \(String(format: "%.2f", currentTime))s 应用「\(name)」")
    }

    func deleteAction(named name: String) {
        guard let clip = project.actionList.first(where: { $0.name == name }) else { return }
        do { try applyActionPlacement(.deleteSource(clip.id)) }
        catch { showToast(error.localizedDescription, error: true) }
    }

    func cycleAll(times: Int) {
        var draft = project
        do {
            let result = try TimelineCycle.repeatTail(&draft,from:0,to:project.duration,times:times)
            mutate(label:"循环时间轴",coalesce:0) { $0 = draft }
            showToast(result.summary)
        } catch { showToast(error.localizedDescription,error:true) }
    }

    // MARK: - Audio playback & waveform

    func attachAudioPlayer() {
        audioPlayer?.stop()
        audioPlayer = nil
        waveformTask?.cancel()
        waveformTask = nil
        guard let audio = project.audio, let url = ProjectStore.audioURL(fileName: audio.fileName) else {
            waveform = nil
            waveformAudio = nil
            return
        }
        audioPlayer = try? AVAudioPlayer(contentsOf: url)
        audioPlayer?.prepareToPlay()
        if waveformAudio != audio {
            waveform = nil
            waveformAudio = audio
        }
        if waveform == nil {
            let epoch = documentEpoch
            waveformTask = Task.detached(priority: .utility) { [weak self] in
                guard !Task.isCancelled else { return }
                let buckets = LipSync.waveform(url: url, buckets: 240, duration: audio.duration)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.documentEpoch == epoch, self.project.audio == audio else { return }
                    self.waveform = buckets
                }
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
