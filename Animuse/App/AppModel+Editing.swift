private var uiTestScreenOpened = false

import SwiftUI
import UIKit

extension AppModel {

    // MARK: - Canvas gestures

    func dragBegan(at p: Vec2, size: CGSize) {
        let pose = self.pose
        let st = viewState(pose: pose, size: size)
        let world = st.world(fromScreen: p)
        inputActive = true
        activeCanvasSnap = canvasSnapForStage
        if tool == .pan {
            drag = DragState(kind: .pan, boneID: nil, startWorld: world, startState: st, startCenter: st.center,
                             accum: 0, lastRaw: 0, baseRot: 0, baseX: 0, baseY: 0, parentAngle: 0, restAngle: 0)
            return
        }
        if let hit = pose.hitBone(at: world, tolerance: 28 / st.scale) {
            selection = .bone(hit.id)
            let t = currentTime
            var ds = DragState(kind: .rotate, boneID: hit.id, startWorld: world, startState: st, startCenter: st.center,
                               accum: hit.anim.rotation.value(at: t), lastRaw: rawAngle(hit, world: world, pose: pose),
                               baseRot: hit.anim.rotation.value(at: t), baseX: hit.anim.x.value(at: t), baseY: hit.anim.y.value(at: t),
                               parentAngle: pose.parentWorldAngle(of: hit), restAngle: hit.restAngle * Angle.deg2rad)
            switch tool {
            case .rotate: ds.kind = .rotate
            case .ik: ds.kind = .ik
            case .move: ds.kind = .move
            case .draw, .points, .weight, .scatter: ds.kind = .rotate
            case .pan: ds.kind = .pan
            }
            // IK handles translate instead of rotating; the chain follows through live IK.
            if hit.isIKTarget || hit.tags.contains("local-rig:pin") { ds.kind = .move }
            drag = ds
        } else {
            drag = DragState(kind: .pan, boneID: nil, startWorld: world, startState: st, startCenter: st.center,
                             accum: 0, lastRaw: 0, baseRot: 0, baseX: 0, baseY: 0, parentAngle: 0, restAngle: 0)
        }
    }

    private func rawAngle(_ bone: Bone, world: Vec2, pose: Pose) -> Double {
        let head = pose.boneHead(bone)
        return (world - head).angle - pose.parentWorldAngle(of: bone) - bone.restAngle * Angle.deg2rad
    }

    func dragChanged(at p: Vec2) {
        guard var ds = drag else { return }
        let world = ds.startState.world(fromScreen: p)
        let pose = self.pose
        if let id = ds.boneID, pose.inactiveBoneIDs.contains(id) { return }
        switch ds.kind {
        case .pan:
            viewCenter = ds.startCenter - (world - ds.startWorld)
        case .rotate:
            guard let bone = project.bone(ds.boneID) else { return }
            let raw = rawAngle(bone, world: world, pose: pose)
            ds.accum += Angle.difference(raw, ds.lastRaw) * Angle.rad2deg
            ds.lastRaw = raw
            drag = ds
            setBoneValue(bone.id, .rotation, activeCanvasSnap.angle(ds.accum))
        case .move:
            guard let bone = project.bone(ds.boneID) else { return }
            let unsnapped = world - ds.startWorld
            let initialHead = bone.head + Vec2(ds.baseX, ds.baseY)
            // Root heads, pins and standalone handles are in project space.
            // Do not pass a world grid adjustment into a nested parent-local track.
            let delta = bone.parentID == nil && bone.parentCut(at:currentTime) == nil
                ? activeCanvasSnap.point(initialHead + unsnapped) - initialHead : unsnapped
            if bone.tags.contains("local-rig:pin") {
                var copy = project
                let position = bone.head + Vec2(ds.baseX, ds.baseY) + delta
                if copy.autoFreezePoses == true {
                    do {
                        try PoseKeys.capture(bone.id,at:currentTime,requiring:[.bone(bone.id,.x),.bone(bone.id,.y)],in:&copy)
                    } catch { showToast(error.localizedDescription,error:true); return }
                }
                if (try? LocalRigTools.apply(.movePin(id:bone.id,time:currentTime,position:position),in:&copy)) != nil,
                   copy != project { mutate(label:"局部针骨") { $0 = copy } }
                return
            }
            if bone.isIKTarget, let tip = project.bones.first(where: {
                $0.ikChain != nil && !pose.inactiveBoneIDs.contains($0.id) &&
                $0.ikTargets(at:currentTime).contains(where:{ $0.id == bone.id })
            }) {
                dragChain(tip:tip.id,position:bone.head + Vec2(ds.baseX,ds.baseY) + delta,handle:bone.id)
                return
            }
            if project.autoFreezePoses == true {
                writePose([.init(bone.id,.x,ds.baseX+delta.x),.init(bone.id,.y,ds.baseY+delta.y)],at:currentTime,label:"移动骨骼")
                return
            }
            mutate { p in
                guard let i = p.boneIndex(bone.id) else { return }
                p.bones[i].anim.x.setKey(time: currentTime, value: ds.baseX + delta.x)
                p.bones[i].anim.y.setKey(time: currentTime, value: ds.baseY + delta.y)
            }
        case .ik:
            guard let bone = project.bone(ds.boneID) else { return }
            if bone.ikChain != nil {
                dragChain(tip: bone.id, position: activeCanvasSnap.point(world))
                return
            }
            if project.chainOwnsRotation(bone.id) || (bone.parentID.map { project.chainOwnsRotation($0) } ?? false) {
                showToast("请拖动多段 IK 的末端或目标手柄", error: true)
                return
            }
            if let handle = project.bone(bone.ikTargetID), handle.isIKTarget, handle.parentID == nil {
                let delta = activeCanvasSnap.point(world) - handle.head
                if project.autoFreezePoses == true {
                    writePose([.init(handle.id,.x,delta.x),.init(handle.id,.y,delta.y)],at:currentTime,label:"拖动 IK 手柄")
                    return
                }
                mutate(label: "拖动 IK 手柄") { p in
                    guard let i = p.boneIndex(handle.id) else { return }
                    IK.setChainKey(delta.x, at: currentTime, on: &p.bones[i].anim.x)
                    IK.setChainKey(delta.y, at: currentTime, on: &p.bones[i].anim.y)
                }
                return
            }
            let ancestor = project.bone(bone.parentID)
            if bone.ikLocked == true || ancestor?.ikLocked == true ||
                bone.parentCut(at: currentTime) != nil || ancestor?.parentCut(at: currentTime) != nil {
                let keys = IK.gestureAngles(tip: bone, at: world, pose: pose)
                guard !keys.isEmpty else { return }
                if project.autoFreezePoses == true {
                    writePose(keys.map { .init($0.0,.rotation,$0.1) },at:currentTime,label:"拖动受限 IK")
                    return
                }
                mutate(label: "拖动受限 IK") { p in
                    for (id, value) in keys {
                        if let i = p.boneIndex(id) { IK.setChainKey(value, at: currentTime, on: &p.bones[i].anim.rotation) }
                    }
                }
                return
            }
            if let parent = ancestor {
                let root = pose.boneHead(parent)
                let sol = IK.solve(root: root, l1: parent.length, l2: bone.length, target: world, bend: bone.bendSign)
                let parentRestWorld = pose.parentWorldAngle(of: parent) + parent.restAngle * Angle.deg2rad
                let parentDelta = Angle.difference(sol.a, parentRestWorld) * Angle.rad2deg
                let boneDelta = Angle.difference(sol.b, sol.a + bone.restAngle * Angle.deg2rad) * Angle.rad2deg
                if project.autoFreezePoses == true {
                    writePose([.init(parent.id,.rotation,parentDelta),.init(bone.id,.rotation,boneDelta)],at:currentTime,label:"拖动 IK")
                    return
                }
                mutate { p in
                    if let i = p.boneIndex(parent.id) { p.bones[i].anim.rotation.setKey(time: currentTime, value: parentDelta) }
                    if let i = p.boneIndex(bone.id) { p.bones[i].anim.rotation.setKey(time: currentTime, value: boneDelta) }
                }
            } else {
                let head = pose.boneHead(bone)
                let raw = (world - head).angle - pose.parentWorldAngle(of: bone) - bone.restAngle * Angle.deg2rad
                setBoneValue(bone.id, .rotation, Angle.normalize(raw) * Angle.rad2deg)
            }
        }
    }

    func dragEnded() {
        drag = nil
        inputActive = false
    }

    // MARK: - Bones

    func uniqueBoneName(_ base: String = "bone") -> String {
        var i = 1
        while project.bones.contains(where: { $0.name == "\(base)_\(i)" }) { i += 1 }
        return "\(base)_\(i)"
    }

    func addBone(childOf parentID: UUID?) {
        let name = uniqueBoneName()
        var newID: UUID?
        mutate { p in
            if let pid = parentID, let parent = p.bone(pid) {
                let b = Bone(name: name, parentID: pid, head: Vec2(parent.length, 0), length: 70, restAngle: 0)
                p.bones.append(b)
                newID = b.id
            } else {
                let b = Bone(name: name, parentID: nil, head: Vec2(p.canvasWidth / 2, p.canvasHeight / 2), length: 90, restAngle: -90)
                p.bones.append(b)
                newID = b.id
            }
        }
        if let id = newID { selection = .bone(id) }
    }

    func deleteSelected() {
        switch selection {
        case .bone(let id): mutate { $0.removeBone(id) }
        case .layer(let id):
            if let root = CelExposure.parent(for: id, in: project), id != root {
                // Switch values are ordered drawing indices. A generic deletion
                // would silently retarget every later exposure.
                showToast("请在曝光表移除切点或置空，不能直接删除画格轨中的画稿。", error: true)
                return
            }
            var draft = project
            do { try draft.removeLayerCheckingMattes(id) }
            catch { showToast(error.localizedDescription,error:true); return }
            mutate { $0 = draft }
        case .none: break
        }
        selection = .none
    }

    func renameSelected(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        switch selection {
        case .bone(let id): mutate { p in if let i = p.boneIndex(id) { p.bones[i].name = trimmed } }
        case .layer(let id): mutate { p in if let i = p.layerIndex(id) { p.layers[i].name = trimmed } }
        case .none: renameCurrentDocument(trimmed)
        }
    }

    func setBendSign(_ sign: Double) {
        guard case .bone(let id) = selection else { return }
        mutate { p in if let i = p.boneIndex(id) { p.bones[i].bendSign = sign } }
    }

    func resetBonePose(_ id: UUID) {
        mutate { p in
            guard let i = p.boneIndex(id) else { return }
            for k in BoneProperty.allCases { p.bones[i].anim[k].clear() }
        }
    }

    // MARK: - Layers

    func addImageLayer(image: UIImage, name: String, stamp: MediaIdentity? = nil) {
        let prepared = image.normalized(maxSide: 1600)
        guard let data = prepared.pngData() else { showToast("无法读取图片", error: true); return }
        let w = Double(prepared.size.width * prepared.scale)
        let h = Double(prepared.size.height * prepared.scale)
        guard w > 0, h > 0 else { return }
        let fit = min(1.0, (project.canvasWidth * 0.6) / max(w, h))
        let size = Vec2(w * fit, h * fit)
        let center = canvasCenter
        let asset = Asset(name: name, pngBase64: data.base64EncodedString())
        var layer = Layer(name: name, kind: .image, order: project.maxOrder + 10, assetID: asset.id,
                          pivot: center, bounds: Rect(center: center, size: size))
        layer.externalMedia = stamp
        mutate { p in
            p.assets.append(asset)
            p.layers.append(layer)
        }
        selection = .layer(layer.id)
        showToast("已添加图层 \(name)")
    }

    func toggleLayerVisibility(_ id: UUID) {
        mutate { p in if let i = p.layerIndex(id) { p.layers[i].visible.toggle() } }
    }

    func moveLayer(_ id: UUID, up: Bool) {
        mutate { p in
            let sorted = p.sortedLayers
            guard let idx = sorted.firstIndex(where: { $0.id == id }) else { return }
            let other = up ? idx + 1 : idx - 1
            guard other >= 0, other < sorted.count else { return }
            let a = sorted[idx], b = sorted[other]
            if let i = p.layerIndex(a.id), let j = p.layerIndex(b.id) {
                let o = p.layers[i].order
                p.layers[i].order = p.layers[j].order
                p.layers[j].order = o
            }
        }
    }

    func toggleBinding(layer: UUID, bone: UUID) {
        if let source = project.layer(layer), source.hasPointRig || source.hasPoseOffsets || source.tags.contains("local-rig:weighted") || source.jointPatch != nil {
            showToast("请在专用工具里编辑该图层的绑定。",error:true)
            return
        }
        mutate { p in
            guard let i = p.layerIndex(layer) else { return }
            if let k = p.layers[i].boundBoneIDs.firstIndex(of: bone) {
                p.layers[i].boundBoneIDs.remove(at: k)
            } else if p.layers[i].boundBoneIDs.count < 4 {
                p.layers[i].boundBoneIDs.append(bone)
            }
            if p.layers[i].boundBoneIDs.count > 1 { p.layers[i].bindingMode = .smooth }
        }
    }

    func setBindingMode(_ mode: BindingMode) {
        guard case .layer(let id) = selection, let l = project.layer(id),
              !l.hasPointRig, l.hasPoseOffsets == false, l.jointPatch == nil, !l.tags.contains("local-rig:weighted") else { return }
        mutate { p in if let i = p.layerIndex(id) { p.layers[i].bindingMode = mode } }
    }

    func resetLayerAnimation(_ id: UUID) {
        mutate { p in if let i = p.layerIndex(id) { p.layers[i].anim = LayerAnimation() } }
    }

    // MARK: - Characters

    func addCharacter(_ spec: CharacterSpec) {
        mutate { p in
            CharacterFactory.insert(spec, into: &p)
        }
        showToast("已添加角色 \(spec.name)")
    }

    // MARK: - AI planning

    func savePlannerSettings(credentialChanged: Bool = false) {
        // A different window changing tools must never overwrite (or clear) a newer key.
        if credentialChanged && !Keychain.save(key: "cloud.apiKey", value: cloudAPIKey) {
            let warning = "钥匙串更新失败，已保留原密钥。请解锁设备后重试。"
            cloudStatus = warning
            showToast(warning, error: true)
            return
        }
        let d = UserDefaults.standard
        // A second window may still hold the previous credential. Never let
        // it bind a historical catalog to a different saved account.
        d.removeObject(forKey:"chat.cloud.scope")
        d.set(cloudBaseURL, forKey: "cloud.baseURL")
        d.set(cloudModel, forKey: "cloud.model")
        d.set(cloudProvider.rawValue, forKey: "cloud.provider")
        d.set(detectedModels, forKey: "cloud.models")
        d.set(plannerKind.rawValue, forKey: "planner.kind")
        if !cloudAPIKey.isEmpty, Keychain.load(key:"cloud.apiKey") == cloudAPIKey {
            d.set(chatCloudScope.uuidString,forKey:"chat.cloud.scope")
        }
    }

    func runPlanner(prompt: String) async {
        await generateAnimation(prompt, inChat: false)
    }

    func runPreviewIfRequested() async {
        // `-ui-test-open <screen>`: open one screen directly so a UI test can sweep its buttons.
        // Once per launch: the task that calls this can start again when another screen is presented.
        let launchArgs = CommandLine.arguments
        if let i = launchArgs.firstIndex(of: "-ui-test-open"), i + 1 < launchArgs.count, !uiTestScreenOpened {
            uiTestScreenOpened = true
            onboardingSeen = true
            let target = launchArgs[i + 1]
            try? await Task.sleep(nanoseconds: 800_000_000)
            switch target {
            case "settings":
                plannerKind = .cloud
                showChatSettings = true
            case "projects":
                showChatProjects = true
            case "log":
                chatMessages = [ChatMessage(role: .user, text: "挥挥手，然后跳两下"),
                                ChatMessage(role: .assistant, text: "好了：挥手 ×3、跳跃 ×2")]
                showChatLog = true
            case "onboarding":
                showOnboarding = true
            default:
                if target.hasPrefix("advanced") {
                    showAdvanced = true
                    panel = Panel(rawValue: String(target.dropFirst("advanced".count).dropFirst())) ?? .ai
                }
            }
            return
        }
        // `-ui-test-open-settings`: open Settings with the cloud brain chosen, so a UI test can tap the protocol segments.
        if CommandLine.arguments.contains("-ui-test-open-settings") {
            plannerKind = .cloud
            try? await Task.sleep(nanoseconds: 800_000_000)
            showChatSettings = true
            return
        }
        guard let scenario = previewScenario else { return }
        let prompt: String
        switch scenario {
        case "wave": prompt = "挥挥手"
        case "jump": prompt = "跳一下"
        case "dance": prompt = "跳个舞"
        case "talk": prompt = "说说话"
        case "scene-rain": prompt = "搭一个雨夜街道的场景，加一个红头发戴眼镜的女孩站在路灯下"
        case "svg": importSampleSVG(); play(); return
        case "gesture-point", "gesture-fist":
            // Held for a long time so a still screenshot can show the pose.
            _ = MotionLibrary.apply(MotionRequest(preset: "gesture", side: "left", start: 0, duration: 40, intensity: 1, hint: scenario == "gesture-point" ? "point" : "fist"), to: &project)
            changed()
            play()
            return
        case "speak": prompt = "让它说「你好，我是Animuse」, 然后挥挥手"
        case "export-html": Task { await runPlanner(prompt: "加个标题「Hello」, 导出网页动画") }; return
        case let s where s.hasPrefix("theme-"):
            // "theme-space" → "换成太空场景" so every place can be screenshot by CI.
            let id = String(s.dropFirst("theme-".count))
            prompt = "换成\(SceneComposer.theme(id: id)?.name ?? id)场景"
        case "scene-forest": prompt = "下雨的森林，加一个机器人"
        case "look": prompt = "加一个红头发戴眼镜穿校服的女孩，叫小樱"
        case "advanced", "advanced-layers", "advanced-timeline", "advanced-export", "advanced-bones", "advanced-props":
            panel = Panel(rawValue: String(scenario.dropFirst("advanced".count).dropFirst())) ?? .ai
            showAdvanced = true
            scrub(to: 0)
            play()
            return
        default: prompt = "挥挥手然后跳两下，再跳个舞"
        }
        await runPlanner(prompt: prompt)
        panel = .ai
        scrub(to: 0)
        play()
    }

    func applyPreset(_ name: String, hint: String = "") {
        var plan = PlanSpec()
        var a = ActionSpec()
        a.preset = name
        a.hint = hint
        a.start = 0
        if name == "wave" || name == "point" || name == "clap" {
            if case .bone(let id) = selection, let b = project.bone(id) { a.target = b.name }
        }
        plan.actions = [a]
        let start = currentTime
        let report = ActionApplier.apply(plan, to: &project, at: start)
        lastReport = report
        changed()
        if !isPlaying { scrub(to: start) }
    }
}

extension UIImage {
    /// Redraws the image upright (fixing EXIF orientation) and downscaled so the longest side <= maxSide.
    func normalized(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        let ratio = min(1, maxSide / max(1, longest))
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
