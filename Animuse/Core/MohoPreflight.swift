import Foundation

/// Pure, bounded, project-local preflight. Shared by native exchange review
/// and the chat inspection. No URL, attachment, script, upload or device API.
/// A zero count is not a certificate of third-party compatibility.
enum MohoPreflight {
    enum Level: String, Codable { case omitted, approximation, limit }
    struct Finding: Codable, Hashable {
        let code: String
        let scope: String
        let level: Level
        let count: Int
    }
    struct Receipt: Codable, Hashable {
        let findings: [Finding]
        let counts: [String:Int]
        let verifiedInDesktopMoho: Bool

        var summary: String {
            let message = findings.map { f in
                let prefix = f.level == .limit ? "限制" : (f.level == .omitted ? "不保留" : "近似")
                return "\(prefix)：\(f.scope) ×\(f.count)"
            }
            let list = message.isEmpty ? "未检出已知高风险项" : message.joined(separator: "；")
            return "Moho 交换预检 · \(counts["layers"] ?? 0) 层，\(counts["shapes"] ?? 0) 形状，\(counts["bones"] ?? 0) 骨骼。\(list)。仅核对当前工程，不读外部文件，不代表桌面 Moho 已通过。"
        }
    }

    static func summary(_ project: Project) -> String { inspect(project).summary }

    /// Never disclose a digest, filename, tag, URL or file permission to a model.
    static func overlaySummary(_ p: Project, layerID: UUID? = nil) -> String {
        let head = "Moho 原件回写预检 · 未读取原件，未保存文件。"
        guard p.mohoOrigin != nil else {
            return head + "缺少原件指纹。请从原件新建工程，编辑后重新选择同一原件。"
        }
        if let layerID, p.layer(layerID) == nil { return head + "所选图层不存在。" }
        let scope = p.layers.filter { layerID == nil || $0.id == layerID }
        let keyed = scope.filter { !$0.anim.isEmpty }.count
        let switches = scope.filter { $0.kind == .switchLayer }.count
        let paths = scope.filter { $0.pathFollow != nil }.count
        return head + "已记录原件指纹。范围：\(scope.count) 层（含键 \(keyed)，切换 \(switches)，跟随路径 \(paths)）。"
            + "可核对纯色或透明底色、图层变换、显隐、切换曝光、跟随进度、本地静态描边、骨骼主轨、原骨架内逐点绑定和柔性骨组。共享锚点须一致。这里只统计候选，不判断是否已修改。"
            + "可先说「调整层序 层名 上移」或「延长片长 264帧」（新总帧数）。仅限同级普通矢量调序、原帧率（整数或 23.976 / 29.97 / 59.94）延长至 120 秒内；回写时另查源文件依赖。"
            + "要编辑矢量节点，可说「第24帧 矢量点 导线 0:1 入柄 偏移 0,26」（帧、形状、命令均从 0 开始）。保留首帧和原拓扑，回写只支持可表达的原生锚点与切线。"
            + "请打开 Moho 工程交换，重选同一原件并核对整份差异。保留原文件中的隐藏数据，不支持的改动会中止；只能另存副本。"
    }

    static func inspect(_ p: Project, includeProduction: Bool = false) -> Receipt {
        var findings: [Finding] = [], counts: [String:Int] = [:]
        func issue(_ level: Level, _ code: String, _ scope: String, _ number: Int) {
            if number > 0 { findings.append(.init(code: code, scope: scope, level: level, count: number)) }
        }
        counts["layers"] = p.layers.count
        counts["bones"] = p.bones.count
        counts["actions"] = p.actionList.count
        counts["links"] = p.linkedSceneList.count
        func layers(_ test: (Layer) -> Bool) -> Int {
            p.layers.reduce(0) { $0 + (test($1) ? 1 : 0) }
        }
        func bones(_ test: (Bone) -> Bool) -> Int {
            p.bones.reduce(0) { $0 + (test($1) ? 1 : 0) }
        }
        if p.canvasWidth > 8192 || p.canvasHeight > 8192 || p.fps > 120 ||
            p.duration > 120 || p.layers.count > 1024 || p.bones.count > 512 ||
            p.actionList.count > 256 || p.markersList.count > 4095 {
            issue(.limit,"documentLimits","工程尺寸、时长、帧率或数量超限",1)
        }
        var shapeCount = 0, curves = 0, gradient = 0, inkNoise = 0, pointTint = 0, directional = 0
        var paint = 0, hidden = 0, pressure = 0, dynamic = 0, liquid = 0, reveal = 0
        for layer in p.layers where layer.kind == .vector {
            for shape in layer.art?.shapes ?? [] {
                shapeCount += 1
                if shape.commands.contains(where: { command in
                    switch command { case .cubic, .quad: return true; default: return false }
                }) { curves += 1 }
                if shape.liquidMode != .normal { liquid += 1 }
                if shape.gradient != nil {
                    if isSolidPaint(shape) { paint += 1 } else { gradient += 1 }
                }
                if let ink = shape.ink {
                    hidden += ink.hiddenEdges.count
                    if !ink.stops.isEmpty { pressure += 1 }
                    if ink.stops.contains(where: { $0.hex.uppercased() != (shape.strokeHex ?? "").uppercased() }) { pointTint += 1 }
                    if !ink.keys.isEmpty { reveal += 1 }
                    if ink.keys.contains(where: { $0.route != .serial }) { directional += 1 }
                    if ink.hasNoise || ink.hasBrushKeys || ink.redrawEvery != nil { inkNoise += 1 }
                }
            }
            if layer.hasPointKeys { dynamic += 1 }
        }
        counts["shapes"] = shapeCount
        counts["pointRigLayers"] = layers { $0.hasPointRig }
        counts["flexiLayers"] = layers {
            $0.kind == .vector && $0.bindingMode == .smooth && !$0.boundBoneIDs.isEmpty &&
                ($0.flexibleBoneCount ?? $0.boundBoneIDs.count) > 0
        }
        issue(.approximation,"pointRig","逐点绑定的曲线手柄（退化轮廓细分时丢失绑定）",counts["pointRigLayers"] ?? 0)
        issue(.approximation,"flexi","柔性骨骼权重（保留骨骼范围）",counts["flexiLayers"] ?? 0)
        issue(.omitted,"voiceCues","待配音台词",p.voiceCues?.count ?? 0)
        issue(.omitted,"signalDials","麦克风或手柄控制", (p.microphoneDial == nil ? 0 : 1) + (p.controllerDial == nil ? 0 : 1))
        counts["pointAnimationLayers"] = dynamic
        counts["uniformPaintTracks"] = paint
        issue(.omitted,"sharedStyles","本地样式库与分属性关联（只保留可交换的外观值）",p.sharedStyles.count)
        counts["hiddenEdges"] = hidden
        issue(.omitted,"editorPoints","点工具隐藏标记和多分支联动关系（几何仍可交换）",layers { $0.art?.hasPointLabels == true })
        counts["pressureShapes"] = pressure
        counts["pathFollowers"] = layers { $0.pathFollow != nil }
        if shapeCount == 0 && p.bones.isEmpty {
            issue(.limit, "empty", "缺少可交换矢量形状或骨骼", 1)
        }
        if !includeProduction {
            issue(.omitted,"production","制作标签与注释（默认私密）",layers { $0.production?.tags.isEmpty == false || $0.production?.note.isEmpty == false })
        }
        issue(.omitted,"labels","图层标签色",layers { $0.production?.color != nil })
        issue(.omitted,"media","图像、文字、粒子等非矢量画面", layers { !$0.isContainer && $0.kind != .vector })
        issue(.omitted,"sound","声音及混音", p.audio != nil || p.audioArrangement != nil ? 1 : 0)
        issue(.omitted,"isolation","隔离组的独立合成",layers { $0.isolatedGroup == true })
        issue(.omitted,"matte","蒙版、混合或图层效果", layers { !$0.maskStencils.isEmpty || ($0.blendMode ?? .normal) != .normal || $0.effects?.isActive == true })
        issue(.omitted,"gradient","非纯色渐变",gradient + (p.backgroundGradient != nil ? 1 : 0))
        issue(.omitted,"boolean","液态运算",liquid)
        issue(.omitted,"shapeOrder","形状排序动画",layers { $0.art?.hasStackKeys == true })
        issue(.omitted,"brush","线条噪声、手绘强度键与重绘节拍",inkNoise)
        issue(.omitted,"inkFlow","显露方向与分笔错峰",directional)
        issue(.omitted,"inkColor","局部线色",pointTint)
        issue(.approximation,"reveal","线条显露与粗细",reveal)
        issue(.omitted,"binding","变形笼、弯曲器、关节补片或绑定偏移",layers {
            $0.warpCage != nil || $0.curvers?.isEmpty == false || $0.jointPatch != nil || $0.hasPoseOffsets
        })
        issue(.omitted,"rig","IK、动力学、换父或延迟约束",bones {
            $0.ikTargetID != nil || $0.ikChain != nil || $0.fkFollow != nil || $0.dynamics != nil || $0.parentCuts?.isEmpty == false
        })
        issue(.omitted,"reference","外部引用的活链接",p.linkedSceneList.count)
        issue(.omitted,"depth","多平面、摄影效果或跟拍", p.camera.multiplane != nil ||
                p.camera.exposure?.active == true || p.camera.subjectCues?.isEmpty == false ? 1 : 0)
        issue(.omitted,"special","专用层或三维源",layers { $0.meshStage != nil || $0.stageLane != nil })
        issue(.approximation,"cycle","活引用烘焙",p.actionInstanceList.count)
        issue(.approximation,"path","沿径姿态、进度及偏移", counts["pathFollowers"] ?? 0)
        issue(.approximation,"skinning","平滑权重",layers { !$0.boundBoneIDs.isEmpty && $0.bindingMode == .smooth })
        issue(.approximation,"curves","贝塞尔控制柄",curves)
        issue(.approximation,"ink","逐点宽度",pressure)
        return Receipt(findings: findings, counts: counts, verifiedInDesktopMoho: false)
    }

    /// Two or more identical stops are an editable RGBA color track.
    static func isSolidPaint(_ shape: VectorShape) -> Bool {
        func solid(_ g: Gradient) -> Bool {
            g.toHex == g.fromHex && (g.stops?.allSatisfy { $0.hex == g.fromHex } ?? true)
        }
        guard let g = shape.gradient, solid(g) else { return false }
        return shape.paintStyle?.keys.allSatisfy { solid($0.gradient) } ?? true
    }
}
