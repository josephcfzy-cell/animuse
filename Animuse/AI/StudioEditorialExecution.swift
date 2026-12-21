import Foundation

extension StudioEditorial {
    private func masterEdit(_ a:ActionSpec,in draft:inout Project) throws -> String {
        let n = Int(a.from), slot = "镜\(n + 1)"
        let old = draft.filmMaster?.cuts ?? []
        let detail: String
        switch self {
        case .insert:
            try draft.masterInsert(source:Int(a.to),start:Int(a.x),count:Int(a.value),at:n,scene:a.text)
            detail = "插入\(slot) · 源\(Int(a.to)) [\(Int(a.x)),\(Int(a.x+a.value))) · 场次「\(a.text)」"
        case .moveScene:
            try draft.masterMoveScene(at:n,direction:a.shape == "previous" ? -1 : 1)
            detail = "\(slot)所在的连续场次「\(StudioDiscovery.label(old[n].scene))」整体" + (a.shape == "previous" ? "前移一场" : "后移一场")
        case .move:
            try draft.masterMove(from:n,to:Int(a.to))
            detail = "\(slot) → 镜\(Int(a.to)+1)，按移动后的新顺序编号"
        case .duplicate:
            try draft.masterDuplicate(at:n,to:Int(a.to))
            detail = "复制\(slot)到镜\(Int(a.to)+1)，复用来源，不复制文件"
        case .trim:
            try draft.masterTrim(at:n,start:Int(a.x),count:Int(a.value))
            detail = "\(slot) · 源\(old[n].source) [\(Int(a.x)),\(Int(a.x+a.value))) · 共 \(Int(a.value)) 帧"
        case .sound:
            try draft.masterSound(at:n,gain:a.value,lead:Int(a.x),tail:Int(a.y),fadeIn:Int(a.moveX),fadeOut:Int(a.moveY))
            let source = old[n].soundSource
            let audio = source == 0 ? draft.audio != nil : draft.filmMaster?.sources[source-1].hasAudio == true
            detail = "\(slot) · 增益 ×\(a.value) · 先入 \(Int(a.x)) 帧，延出 \(Int(a.y)) 帧，淡入/淡出 \(Int(a.moveX))/\(Int(a.moveY)) 帧" +
                (audio ? "；未写音频文件" : "；当前来源无声，仅保存混音设置")
        case .scene:
            try draft.masterScene(at:n,scene:a.text)
            detail = "\(slot) · 场次改为「\(a.text)」"
        case .remove:
            try draft.masterRemove(at:n)
            detail = "删除\(slot) · 源\(old[n].source) 入点 \(old[n].start)，共 \(old[n].count) 帧。保留来源"
        case .split:
            try draft.masterSplit(at:n,offset:Int(a.value))
            detail = "\(slot) · 镜内第 \(Int(a.value)) 帧起另作一镜，保留总片长"
        default: throw FilmMaster.Problem.range
        }
        return detail + "\n母时间轴 \(draft.filmMaster?.cuts.count ?? 0) 镜 / \(draft.filmMaster?.frames ?? 0) 帧 · 未合片"
    }

    private func rigEdit(_ a:ActionSpec,in draft:inout Project) throws -> String {
        let matches = draft.rigSetList.filter { $0.name.caseInsensitiveCompare(a.target) == .orderedSame }
        guard matches.count == 1, let group = matches.first, let bone = StudioActions.exactBone(a.switchTo,in:draft) else {
            throw RigSetError.missingBone
        }
        switch self {
        case .facing,.clearFacing:
            let next = RigFacing(rawValue:a.shape)
            try draft.setRigFacing(group:group.id,root:bone.id,facing:next)
            return "\(a.switchTo) · \(bone.rigFacing?.title ?? "未标记") → \(next?.title ?? "未标记")，不重画角色"
        case .path:
            let path = try draft.rigContainers(of:group.id).compactMap { draft.bone($0)?.name }
            let n = try draft.selectRigPath(group:group.id,root:bone.id,at:a.from)
            let when = try draft.rigTime(a.from)
            return "\(when)s · \((path + [a.switchTo]).joined(separator:" → ")) · 写入 \(n) 个切点"
        case .motion:
            let n = try draft.followRigMotion(group:group.id,driver:bone.id,from:a.from,to:a.to,threshold:a.value)
            return "\(a.from)–\(a.to)s，跟随「\(a.switchTo)」世界位移 · 阈值 \(a.value) px/帧 · 新增 \(n) 个切点"
        default: throw RigSetError.missingBone
        }
    }

    private static func unique(_ name:String,among names:[String]) -> Bool {
        let key = TargetResolver.normalize(name)
        return UUID(uuidString:name) == nil && !names.contains { TargetResolver.normalize($0) == key }
    }
    private static func local(_ name:String,in p:Project) throws -> Bone {
        guard let b = StudioActions.exactBone(name,in:p), !b.tags.contains("local-rig:anchor"),
              !p.linkedSceneList.contains(where: { $0.bones.values.contains(b.id) }) else { throw RigSetError.linkedSource }
        return b
    }
    private func boneEdit(_ a:ActionSpec,in draft:inout Project) throws -> String {
        if self == .add {
            guard Self.unique(a.target,among:draft.bones.map(\.name)) else { throw RigSetError.duplicateName }
            let parent = a.shape == "child" ? try Self.local(a.switchTo,in:draft) : nil
            guard parent?.isIKTarget != true else { throw RigSetError.handle }
            let bone = Bone(name:a.target,parentID:parent?.id,head:Vec2(a.x,a.y),length:a.size,restAngle:a.rotate)
            draft.bones.append(bone)
            let coordinates = parent == nil ? "根骨 · 世界坐标" : "父骨「\(a.switchTo)」局部坐标"
            return "\(coordinates) (\(a.x),\(a.y)) · 长 \(a.size) · 静止角 \(a.rotate)°，未绑画稿"
        }
        let bone = try Self.local(a.target,in:draft)
        guard let i = draft.boneIndex(bone.id) else { throw RigSetError.missingBone }
        if self == .renameBone {
            guard Self.unique(a.switchTo,among:draft.bones.map(\.name)) else { throw RigSetError.duplicateName }
            draft.bones[i].name = a.switchTo
            return "改为「\(a.switchTo)」，绑定关系与关键帧不变"
        }
        // A generic removeBone prunes entire descendant subtrees and bindings.
        // This command is intentionally narrower: reject even one side effect.
        guard draft.children(of:bone.id).isEmpty, !bone.isIKTarget, bone.ikTargetID == nil,
              bone.anim.isEmpty, bone.dynamics == nil, bone.smartChannels == nil, bone.parentCuts == nil,
              !draft.actionList.contains(where: { $0.bones[bone.id] != nil }),
              !draft.smartBoneList.contains(where: { $0.boneID == bone.id || $0.targets.contains(where: { $0.targetID == bone.id }) })
        else { throw RigSetError.incompleteArt }
        var expected = draft
        expected.bones.remove(at:i)
        draft.removeBone(bone.id)
        guard draft == expected else { throw RigSetError.incompleteArt }
        return "仅删除这一根未绑定、无动画的末骨"
    }

    private func layerEdit(_ a:ActionSpec,in draft:inout Project) throws -> String {
        guard let layer = StudioActions.exactLayer(a.target,in:draft), let i = draft.layerIndex(layer.id),
              LayerMetadataEdit.localIDs(in:draft).contains(layer.id), layer.stageLane == nil else {
            throw LayerMetadataEdit.Problem.readOnly
        }
        switch self {
        case .rename:
            guard Self.unique(a.switchTo,among:draft.layers.map(\.name)) else { throw RigSetError.duplicateName }
            draft.layers[i].name = a.switchTo
            return "图层改为「\(a.switchTo)」，保留原有 ID、蒙版与动画"
        case .eye:
            draft.layers[i].visible = a.shape == "show"
            return (a.shape == "show" ? "打开" : "关闭") + "该层眼睛；动画、切换及父层显隐不变"
        case .order:
            let planes = draft.planeDistances(), allowed = LayerMetadataEdit.localIDs(in:draft)
            let depth = draft.camera.multiplane?.enabled == true
            guard !depth || !draft.layers.contains(where:{ $0.parentID == layer.parentID && $0.planeTravel != nil })
            else { throw LayerMetadataEdit.Problem.target }
            let siblings = draft.sortedLayers.filter {
                $0.parentID == layer.parentID && (!depth || planes[$0.id] == planes[layer.id])
            }
            let slots = siblings.filter { $0.stageLane == nil && allowed.contains($0.id) }
            // Equal order keys are resolved by name by the scene; do not reassign
            // those silently. Never cross an external slot, move a switch drawing
            // into another cel, or rewrite any unrelated level.
            guard let k = slots.firstIndex(where: { $0.id == layer.id }),
                  Set(siblings.map(\.order)).count == siblings.count else { throw LayerMetadataEdit.Problem.target }
            let dest: Int
            switch a.shape { case "up": dest = k+1; case "down": dest = k-1; case "front": dest = slots.count-1; default: dest = 0 }
            guard slots.indices.contains(dest) else { throw LayerMetadataEdit.Problem.target }
            let range = min(slots[k].order,slots[dest].order)...max(slots[k].order,slots[dest].order)
            guard !siblings.contains(where: { range.contains($0.order) && ($0.stageLane != nil || !allowed.contains($0.id)) })
            else { throw LayerMetadataEdit.Problem.readOnly }
            var reordered = slots
            reordered.remove(at:k); reordered.insert(layer,at:dest)
            let byID = Dictionary(uniqueKeysWithValues:draft.layers.indices.map { (draft.layers[$0].id,$0) })
            for j in min(k,dest)...max(k,dest) {
                guard let idx = byID[reordered[j].id] else { throw LayerMetadataEdit.Problem.target }
                draft.layers[idx].order = slots[j].order
            }
            return "同父级\(depth ? "同景深" : "")，从底向上第 \(k+1) → \(dest+1) 层"
        case .copy,.flip:
            if self == .copy, ["branch","mirrorBranch"].contains(a.shape) {
                let snapshot = try LayerTransfer(layer.id,from:draft)
                let mirror = a.shape == "mirrorBranch"
                try snapshot.paste(into:&draft,as:a.switchTo,offset:Vec2(a.x,a.y),mirrored:mirror)
                return (mirror ? "镜像复制" : "复制") + snapshot.summary + " → 「\(a.switchTo)」偏移 \(a.x),\(a.y)"
            }
            if self == .flip, a.shape == "branch" {
                try LayerTransfer.mirror(layer.id,in:&draft)
                return "以画布中线镜像整个分支；原画、绑定和通道保持可编辑"
            }
            guard layer.kind == .vector, layer.art != nil, layer.parentID == nil, layer.childIDs.isEmpty,
                  layer.rigDriverIDs.isEmpty, layer.maskStencils.isEmpty, layer.jointPatch == nil,
                  layer.hasPoseOffsets == false, layer.pathFollow == nil, layer.warpCage == nil, !layer.hasCurvers,
                  layer.smartShapes == nil, layer.smartChannels == nil, layer.externalMedia == nil,
                  !draft.layers.contains(where: { $0.pathFollow?.guide == layer.id || $0.maskStencils.contains(where: { $0.source == layer.id }) }),
                  !draft.actionList.contains(where: { $0.layers[layer.id] != nil }),
                  !draft.smartBoneList.contains(where: { $0.targets.contains(where: { $0.targetID == layer.id }) })
            else { throw LayerMetadataEdit.Problem.target }
            if self == .copy {
                guard draft.layers.count < 16384, draft.maxOrder <= Int.max-10,
                      Self.unique(a.switchTo,among:draft.layers.map(\.name)) else { throw LayerMetadataEdit.Problem.target }
                // A value copy (including keyed points), not Clipboard.paste:
                // pasting there synthesizes an extra frame-0 transform key.
                var fresh = layer; fresh.id = UUID(); fresh.name = a.switchTo; fresh.order = draft.maxOrder + 10
                draft.layers.append(fresh)
                return "原位复制为「\(a.switchTo)」，置顶并保留静态画稿及本层关键帧"
            }
            guard layer.anim.x.modifier == nil, layer.anim.rotation.modifier == nil,
                  !layer.hasPaintKeys, layer.art?.shapes.allSatisfy({ $0.gradient == nil }) == true else { throw LayerMetadataEdit.Problem.target }
            Mirror.flipLayer(layer.id,in:&draft)
            return "以画布中线水平镜像画稿、位置和旋转，不复制其他图层"
        default: throw LayerMetadataEdit.Problem.target
        }
    }

    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        let bad = "bad " + rawValue
        guard valid(a), t.isFinite, t >= 0, t <= p.duration, prerequisite(in:p) == nil else { return (t,bad) }
        var draft = p
        let detail: String
        do {
            switch self {
            case .insert,.move,.trim,.sound,.scene,.remove,.split,.duplicate,.moveScene: detail = try masterEdit(a,in:&draft)
            case .facing,.clearFacing,.path,.motion: detail = try rigEdit(a,in:&draft)
            case .eye,.order,.rename,.copy,.flip: detail = try layerEdit(a,in:&draft)
            case .add,.renameBone,.deleteBone: detail = try boneEdit(a,in:&draft)
            case .maskMembers where a.shape == "fill" || a.shape == "full":
                guard let group = StudioActions.exactLayer(a.target,in:draft),
                      let child = StudioActions.exactLayer(a.switchTo,in:draft),
                      child.kind == .vector, child.parentID == group.id, var policy = group.memberMask,
                      let index = policy.rules.firstIndex(where:{ $0.child == child.id && $0.role != .skip }),
                      (policy.rules[index].excludeStrokes == true) != (a.shape == "fill") else { return (t,bad) }
                policy.rules[index].excludeStrokes = a.shape == "fill" ? true : nil
                try GroupCompositeEdit.routeMask(target:group.id,policy:policy,in:&draft)
                detail = "只修改联动来源「\(child.name)」：\(a.shape == "fill" ? "排除描边" : "计入描边")；保留原画和其他规则"
            case .maskMembers where a.shape == "expand" || a.shape == "unexpand":
                guard let group = StudioActions.exactLayer(a.target,in:draft),
                      let child = StudioActions.exactLayer(a.switchTo,in:draft),
                      child.parentID == group.id, var policy = group.memberMask,
                      let index = policy.rules.firstIndex(where:{ $0.child == child.id && $0.role != .skip && !$0.role.silhouettes }),
                      (policy.rules[index].expandPixel == true) != (a.shape == "expand") else { return (t,bad) }
                policy.rules[index].expandPixel = a.shape == "expand" ? true : nil
                try GroupCompositeEdit.routeMask(target:group.id,policy:policy,in:&draft)
                detail = "只修改联动来源「\(child.name)」：\(a.shape == "expand" ? "外扩一像素" : "取消外扩")；保留原画和其他规则"
            case .maskMembers where a.shape == "join":
                guard let group = StudioActions.exactLayer(a.target,in:draft),
                      let child = StudioActions.exactLayer(a.switchTo,in:draft) else { return (t,bad) }
                try GroupCompositeEdit.appendReceiver(child.id,target:group.id,in:&draft)
                detail = "将「\(child.name)」移至「\(group.name)」组内顶层，接收现有联动蒙版和组变换。保留画稿与关键帧"
            case .maskMembers:
                guard let group = StudioActions.exactLayer(a.target,in:draft),
                      let pairs = Self.memberRules(a.switchTo) else { return (t,bad) }
                var rules = [MemberMask.Rule]()
                for (name,role,fill,expand) in pairs {
                    guard let child = StudioActions.exactLayer(name,in:draft),
                          child.parentID == group.id else { return (t,bad) }
                    rules.append(MemberMask.Rule(child:child.id,role:role,excludeStrokes:fill ? true : nil,expandPixel:expand ? true : nil))
                }
                let policy = MemberMask.Seed(rawValue:a.shape).map { MemberMask(seed:$0,rules:rules) }
                try GroupCompositeEdit.routeMask(target:group.id,policy:policy,in:&draft)
                if let policy {
                    let edits = zip(pairs,rules).map { "\($0.name):\($1.title)" }.joined(separator:"、")
                    let raw = rules.contains { $0.role.silhouettes } ? "；组轮廓仅取直接子层原始并集，忽略眼睛和组透明度" : ""
                    let post = policy.seed != .stack && !group.maskStencils.isEmpty ? "；整组还会叠加原组蒙版" : ""
                    let composite = rules.contains { $0.role.composited } ? "；组合成按实际 Alpha，计入组内蒙版、效果和透明度" : ""
                    detail = "替换「\(group.name)」全部联动规则 · \(policy.seed.title) · \(edits)；其余和新增子层按层序接收，保留本层蒙版\(post)\(raw)\(composite)"
                } else { detail = "关闭「\(group.name)」联动；恢复原组与各子层蒙版" }
            case .maskSplit:
                let exempt = StudioSuite.names(a.switchTo)
                let children = exempt.compactMap { StudioActions.exactLayer($0,in:draft)?.id }
                guard let group = StudioActions.exactLayer(a.target,in:draft), children.count == exempt.count else { return (t,bad) }
                let n = try GroupCompositeEdit.distributeMask(target:group.id,exempt:children,in:&draft)
                detail = "蒙版堆栈由整组改为 \(n) 个子层分别计算；豁免「\(exempt.joined(separator:"、"))」。重叠区域可能改变，保留组隔离"
            case .geometry:
                guard let kind = GeometryPreset.Kind(rawValue:a.shape),
                      Self.unique(a.target,among:p.layers.map(\.name)) else { return (t,bad) }
                let spec = GeometryPreset.Spec(kind:kind,name:a.target,center:Vec2(a.x,a.y),width:a.moveX,height:a.moveY,
                                               fillHex:a.color,strokeHex:a.color2.isEmpty ? nil : a.color2,strokeWidth:a.size,
                                               count:Int(a.from),detail:a.value)
                _ = try GeometryPreset.insert(spec,into:&draft)
                detail = "\(kind.title) · 中心 \(a.x),\(a.y) · \(a.moveX)×\(a.moveY) · 填色 \(a.color) · 描边 \(a.color2.isEmpty ? "无" : a.color2) 宽 \(a.size) · 数量 \(Int(a.from)) 比例 \(a.value)"
            case .size:
                try CanvasFormat.resize(width:a.x,height:a.y,in:&draft)
                detail = CanvasFormat.summary(draft) + "。画稿保留原坐标，不缩放，可能超出边界。"
            case .fill:
                draft.transparentBackground = a.shape == "transparent"
                draft.backgroundGradient = nil
                if !draft.transparentBackground { draft.backgroundHex = a.color }
                detail = CanvasFormat.summary(draft)
            case .gradient:
                draft.transparentBackground = false
                draft.backgroundGradient = Gradient(fromHex:a.color,toHex:a.color2,angleDeg:a.rotate)
                detail = CanvasFormat.summary(draft)
            }
            guard draft != p else { return (t,bad) }
            try ProjectFile.validate(draft)
        } catch { return (t,bad) }
        p = draft
        return (t,detail)
    }
}
