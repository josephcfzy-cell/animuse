import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    // MARK: - Tool dispatch

    func toolBegan(at p: Vec2, size: CGSize, force: Double = 1) {
        pointSnapDrag = nil
        if usePointGuide {
            pause()
            if let gridTime = try? CanvasSnap.frame(currentTime,in:project) { currentTime = gridTime }
        }
        if tool == .draw, useVectorBrush { startVectorStroke() }
        else if tool == .draw, selectedCelTrack != nil { pause() }
        forceAtStart = force > 0.05 ? force : 1
        let st = viewState(pose: pose, size: size)
        let world = st.world(fromScreen: p)
        inputActive = true
        activeCanvasSnap = canvasSnapForStage
        switch tool {
        case .draw:
            activeDrawingGuide = drawingGuide
            let start = activeDrawingGuide == .straight ? activeCanvasSnap.point(world) : activeDrawingGuide.start(world)
            strokePoints = [start]
            strokeForces = [forceAtStart]
        case .weight:
            paintWeights(at: world)
        case .scatter:
            scatterAt(world)
        case .points:
            beginPointEdit(at: world, tolerance: 12 / st.scale)
        default:
            dragBegan(at: p, size: size)
        }
    }

    func toolChanged(at p: Vec2, size: CGSize, force: Double = 1) {
        let st = viewState(pose: pose, size: size)
        let world = st.world(fromScreen: p)
        switch tool {
        case .draw:
            if activeDrawingGuide != .freehand, let first = strokePoints.first {
                let end = activeDrawingGuide == .straight ? activeCanvasSnap.endpoint(world, from:first) : activeDrawingGuide.end(world, from:first)
                strokePoints = [first, end]
                strokeForces = [forceAtStart, force > 0.05 ? force : 1]
                return
            }
            if let last = strokePoints.last, last.distance(to: world) < 2 / st.scale { return }
            reduceVectorStrokeIfNeeded()
            strokePoints.append(world)
            strokeForces.append(force > 0.05 ? force : 1)   // finger touches report 0
        case .weight:
            paintWeights(at: world)
        case .scatter:
            scatterAt(world)
        case .points:
            movePointEdit(to: world)
        default:
            dragChanged(at: p)
        }
    }

    func toolEnded() {
        defer { pointSnapDrag = nil }
        switch tool {
        case .draw:
            finishStroke()
        case .points:
            if let snap = pointSnapDrag, usePointGuide, snap.target != nil {
                do {
                    var draft = project
                    if try snap.finish(in:&draft,selected:selection.layerID,epoch:documentEpoch,revision:revision,playhead:currentTime) {
                        if correctPointPoseLayer == snap.layer, var live = project.layer(snap.layer),live.hasPointKeys,
                           let i = draft.layerIndex(snap.layer),let art = draft.layers[i].vectorArt(at:currentTime),
                           let point = PointEditing.points(in:art).first(where:{ $0.ref == snap.hit.ref }) {
                            try live.correctAllPointPoses(point.ref,to:point.position,at:currentTime)
                            draft.layers[i] = live
                        }
                        mutate(label:"吸附节点",coalesce:0) { $0 = draft }
                    }
                } catch { showToast(error.localizedDescription,error:true) }
            }
            selectedPoint = nil
        default:
            dragEnded()
        }
        inputActive = false
    }

    // MARK: - Freehand

    func legacyStrokeShape() throws -> VectorShape {
        let constrained = activeDrawingGuide != .freehand
        return try VectorBrush.freehand(strokePoints,pressure:strokeForces,width:brushWidth,color:brushColor,
                                         smooth:brushSmooth && !constrained,closed:brushFill && !constrained,guided:constrained)
    }

    private func finishStroke() {
        if vectorTouch != nil { commitVectorStroke(); return }
        defer { strokePoints = []; strokeForces = [] }
        guard strokePoints.count >= 2, let shape = try? legacyStrokeShape() else { return }
        if let root = selectedCelTrack {
            drawInCel(shape, root: root)
            return
        }
        let art = VectorArt(shapes: [shape])
        if brushAppend, let last = project.layers.last(where: { $0.tags.contains("stroke") }), let i = project.layerIndex(last.id) {
            guard !last.hasPointKeys, !last.hasSmartShapes,
                  last.tags.allSatisfy({ !$0.hasPrefix("animuse:linked:") }),
                  !project.linkedSceneList.contains(where:{ $0.groupID == last.id || $0.layers.values.contains(last.id) }) else {
                showToast("该图层已有节点动画或智能修形，不能追加笔画。请关闭追加。", error: true)
                return
            }
            mutate(label:"绘制笔画",coalesce:0) { p in
                guard var art = p.layers[i].art else { return }
                art.shapes.append(shape)
                art.bounds = VectorArt.computeBounds(art.shapes)
                p.layers[i].art = art
                p.layers[i].bounds = art.bounds
            }
            selection = .layer(last.id)
        } else {
            let layer = Layer(name: "stroke \(project.layers.filter { $0.tags.contains("stroke") }.count + 1)", kind: .vector,
                              order: project.maxOrder + 10, art: art, pivot: art.bounds.center, bounds: art.bounds,
                              bindingMode: .smooth, tags: ["stroke", "drawn"])
            mutate(label:"绘制笔画",coalesce:0) { $0.layers.append(layer) }
            selection = .layer(layer.id)
        }
    }

    // MARK: - Weight brush

    var selectedLayerForWeights: Layer? {
        guard case .layer(let id) = selection, let l = project.layer(id), l.isRenderable, l.kind != .particle, !l.hasPointRig, !l.skinBaseIDs.isEmpty else { return nil }
        // The menu, heat map and brush share a value projection. Pin motion
        // is an independent field, never an ordinary paint influence.
        guard l.pinOverlayCount != nil else { return l }
        var brush = l
        brush.boundBoneIDs = l.skinBaseIDs
        brush.pinOverlayCount = nil
        return brush
    }

    /// Vertices of the selected layer's mesh in world space (row-major index = weight override key).
    func meshVertices(for layer: Layer) -> (positions: [Vec2], spec: (bounds: Rect, columns: Int, rows: Int, cell: Double)) {
        let spec = layer.meshSpec()
        return (MeshBuilder.grid(bounds: spec.bounds, columns: spec.columns, rows: spec.rows).positions, spec)
    }

    func paintWeights(at world: Vec2) {
        guard let layer = selectedLayerForWeights, let i = project.layerIndex(layer.id) else { return }
        let bones = layer.boundBoneIDs
        let bone = weightBoneID.flatMap { bones.contains($0) ? $0 : nil } ?? bones.first!
        let spec = layer.meshSpec()
        let grid = MeshBuilder.grid(bounds: spec.bounds, columns: spec.columns, rows: spec.rows)
        let rest = Pose(project: project, time: 0).boneRest
        let lengths = Dictionary(uniqueKeysWithValues: project.bones.map { ($0.id, $0.length) })
        var over = layer.weightOverrides ?? [:]
        var touched = 0
        for (vi, p) in grid.positions.enumerated() {
            let d = p.distance(to: world)
            guard d < weightRadius else { continue }
            var w: [UUID: Double]
            if let existing = over[vi] {
                w = existing
            } else {
                w = [:]
                let auto = MeshBuilder.weights(for: p, bones: bones, mode: layer.bindingMode, rest: rest, lengths: lengths)
                for (k, idx) in auto.idx.enumerated() where auto.w[k] > 1e-6 { w[bones[idx]] = (w[bones[idx]] ?? 0) + auto.w[k] }
            }
            let fall = 1 - (d / weightRadius) * (d / weightRadius)
            let amount = fall * 0.6
            let cur = w[bone] ?? 0
            if weightAdd {
                let new = min(1, cur + amount)
                let others = w.filter { $0.key != bone }.reduce(0) { $0 + $1.value }
                let scale = others > 1e-9 ? (1 - new) / others : 0
                for k in w.keys where k != bone { w[k] = (w[k] ?? 0) * scale }
                w[bone] = new
            } else {
                let new = max(0, cur - amount)
                let removed = cur - new
                w[bone] = new
                let others = w.filter { $0.key != bone }
                let sum = others.reduce(0) { $0 + $1.value }
                if sum > 1e-9 { for k in w.keys where k != bone { w[k] = (w[k] ?? 0) + removed * ((w[k] ?? 0) / sum) } }
                else if bones.count > 1 { for b in bones where b != bone { w[b] = 1 / Double(bones.count - 1) } }
            }
            over[vi] = w
            touched += 1
        }
        guard touched > 0 else { return }
        mutate { p in p.layers[i].weightOverrides = over }
    }

    func resetWeights() {
        guard case .layer(let id) = selection else { return }
        mutate { p in if let i = p.layerIndex(id) { p.layers[i].weightOverrides = nil } }
        showToast("已恢复自动权重")
    }

    func transferWeights(from id:UUID,to target:UUID) {
        guard let source = project.layer(id), let i = project.layerIndex(target),
              TimelineEditing.canEdit(.layer(target,.x),in:project),
              let weights = MeshBuilder.transferPaint(from:source,to:project.layers[i],in:project) else {
            showToast("权重迁移需要使用同一组骨骼和绑定姿势，并且目标网格须覆盖源图层的涂刷区域")
            return
        }
        var draft = project
        draft.layers[i].weightOverrides = weights
        guard (try? ProjectFile.validate(draft)) != nil else {
            showToast("迁移后的权重未通过工程检查")
            return
        }
        mutate(label:"迁移涂刷权重",coalesce:0) { $0 = draft }
        showToast("已将涂刷权重迁移到当前图层")
    }

    /// Auto weight the whole layer towards the chosen bone over a vertical band (AI uses the same path).
    func paintBand(_ bone: UUID, from f0: Double, to f1: Double) {
        guard let layer = selectedLayerForWeights, layer.boundBoneIDs.contains(bone), let i = project.layerIndex(layer.id) else { return }
        let spec = layer.meshSpec()
        let grid = MeshBuilder.grid(bounds: spec.bounds, columns: spec.columns, rows: spec.rows)
        var over = project.layers[i].weightOverrides ?? [:]
        for (vi, p) in grid.positions.enumerated() {
            let f = (p.y - spec.bounds.minY) / max(1, spec.bounds.height)
            if f >= f0 - 1e-9, f <= f1 + 1e-9 { over[vi] = [bone: 1] }
        }
        mutate { p in p.layers[i].weightOverrides = over }
    }

    // MARK: - Scatter brush

    private func scatterLayer(create: Bool) -> Layer? {
        if let l = project.layers.first(where: { $0.tags.contains("scatter") && $0.kind == .particle }) { return l }
        guard create else { return nil }
        let art = PropFactory.art(scatterSprite, colorHex: scatterColor)
        var layer = PropFactory.makeLayer(name: "scatter", art: art, position: .zero, size: scatterSize, order: project.maxOrder + 10, tags: ["particles", "scatter"])
        layer.kind = .particle
        var ps = ParticleSettings()
        ps.kind = "scatter"; ps.scatterPoints = []; ps.count = 0; ps.twinkle = false; ps.spin = 0
        ps.sizeMin = 0.7; ps.sizeMax = 1.3; ps.areaW = project.canvasWidth; ps.areaH = project.canvasHeight
        layer.particle = ps
        layer.pivot = .zero
        project.layers.append(layer)
        return layer
    }

    /// Detaches the current scatter layer so the next dab starts a fresh one.
    func startNewScatterLayer() {
        mutate { p in
            for i in p.layers.indices where p.layers[i].tags.contains("scatter") {
                p.layers[i].tags.removeAll { $0 == "scatter" }
                p.layers[i].tags.append("scattered")
            }
        }
        showToast("下一次落笔会新建散布层")
    }

    func scatterAt(_ world: Vec2) {
        guard let layer = scatterLayer(create: true), let i = project.layerIndex(layer.id), var ps = project.layers[i].particle else { return }
        let pts = ps.scatterPoints ?? []
        if let last = pts.last, last.distance(to: world) < scatterRadius * 0.7 { return }
        var rng = SeededRandom(seed: pts.count + Int(world.x) &* 7919)
        let ang = rng.next() * 2 * .pi, r = sqrt(rng.next()) * scatterRadius
        ps.scatterPoints = pts + [world + Vec2(cos(ang) * r, sin(ang) * r)]
        ps.count = ps.scatterPoints?.count ?? 0
        updateOrdinaryParticle(ps,layer:layer.id)
    }

    // MARK: - Point editing

    var editableArt: VectorArt? {
        guard case .layer(let id) = selection, let l = project.layer(id), l.kind == .vector, let art = l.art,
              pose.switchDrawings[id] == nil else { return nil }
        if usePointGuide || l.hasPointRig || l.hasPointKeys || l.hasSmartShapes || l.hasCurvers || art.hasLiquidShapes || art.hasInk || art.hasPointLabels { return VectorPointPose(layer: l, pose: pose)?.canvas }
        return art
    }

    func editablePoints() -> [ArtPoint] {
        if usePointGuide, let layer = selectedLayer {
            if let snap = pointSnapDrag, layer.id == snap.layer && revision == snap.revision &&
               documentEpoch == snap.epoch && currentTime == snap.playhead { return snap.stage.points }
            return (try? CanvasSnap.PointStage(layer,pose:pose).points) ?? []
        }
        return editableArt.map { PointEditing.visiblePoints(in:$0) } ?? []
    }

    private func beginPointEdit(at world: Vec2, tolerance: Double) {
        selectedPoint = nil
        pointGrabOffset = .zero
        guard case .layer(let id) = selection, let l = project.layer(id), l.kind == .vector, let art = l.art else { return }
        guard pose.switchDrawings[id] == nil else {
            showToast(CanvasSnap.PointProblem.switchTween.localizedDescription,error:true)
            return
        }
        if usePointGuide {
            do {
                let stage = try CanvasSnap.PointStage(l,pose:pose)
                pointSnapDrag = CanvasSnap.PointDrag(stage:stage,layer:id,at:world,tolerance:tolerance,
                    preset:activeCanvasSnap,axis:pointSnapAxis,epoch:documentEpoch,revision:revision,playhead:currentTime)
                selectedPoint = pointSnapDrag?.hit.ref
            } catch { showToast(error.localizedDescription,error:true) }
            return
        }
        if l.hasPointRig || l.hasPointKeys || l.hasSmartShapes || l.hasCurvers || art.hasLiquidShapes || art.hasInk || art.hasPointLabels {
            if isPlaying { pause() }
            guard pointMode == .move else {
                if art.hasBucketRegions {
                    showToast("请先在填色桶中固定联动填色，再增删节点。",error:true)
                    return
                }
                if art.hasPointLabels {
                    showToast("请先在精调路径中解除节点联动、恢复隐藏锚点，再增删节点。",error:true)
                    return
                }
                if l.hasPointRig {
                    showToast("请先在属性中解除逐点绑定，再增删节点。",error:true)
                    return
                }
                if l.hasSmartShapes {
                    showToast("智能修形保留原拓扑。增删节点前，请在骨骼面板移除修形。", error: true)
                    return
                }
                if l.hasCurvers {
                    showToast("请先解除曲线变形、变形网格或沿径弯曲，再改变路径拓扑。", error: true)
                    return
                }
                if art.hasInk {
                    showToast("请先清除线型，再改变路径节点数。", error: true)
                    return
                }
                showToast(art.hasLiquidShapes ? "请先把液态形状改回普通并关闭空心，再改变拓扑。" : "节点动画要保持相同拓扑。先在属性中烘焙当前形状，再增删节点。", error: true)
                return
            }
            let points = editablePoints()
            if let hit = points.min(by: { $0.position.distance(to: world) < $1.position.distance(to: world) }),
               hit.position.distance(to: world) <= tolerance {
                selectedPoint = hit.ref
                pointGrabOffset = hit.position - world
            }
            return
        }
        let pts = PointEditing.points(in: art)
        switch pointMode {
        case .move:
            if let hit = pts.min(by: { $0.position.distance(to: world) < $1.position.distance(to: world) }), hit.position.distance(to: world) <= tolerance {
                selectedPoint = hit.ref
                mutate { p in
                    guard let i = p.layerIndex(id), p.layers[i].art != nil else { return }
                    PointEditing.move(hit.ref, in: &p.layers[i].art!, to: world, moveHandles: hit.ref.role == .anchor)
                    p.layers[i].bounds = p.layers[i].art?.bounds ?? p.layers[i].bounds
                }
            }
        case .insert:
            mutate { p in
                guard let i = p.layerIndex(id), var art2 = p.layers[i].art else { return }
                if let ref = PointEditing.insert(in: &art2, near: world, maxDistance: tolerance) {
                    p.layers[i].art = art2
                    p.layers[i].bounds = art2.bounds
                    p.layers[i].pivot = art2.bounds.center
                    selectedPoint = ref
                }
            }
        case .delete:
            if let hit = pts.min(by: { $0.position.distance(to: world) < $1.position.distance(to: world) }), hit.ref.role == .anchor, hit.position.distance(to: world) <= tolerance {
                mutate { p in
                    guard let i = p.layerIndex(id), var art2 = p.layers[i].art else { return }
                    PointEditing.delete(hit.ref, in: &art2)
                    p.layers[i].art = art2
                    p.layers[i].bounds = art2.bounds
                }
            }
        }
    }

    private func movePointEdit(to world: Vec2) {
        if case .layer(let id) = selection, pose.switchDrawings[id] != nil {
            selectedPoint = nil; pointSnapDrag = nil; return
        }
        if pointSnapDrag != nil || usePointGuide {
            do { try pointSnapDrag?.move(world) }
            catch { pointSnapDrag = nil; selectedPoint = nil; showToast(error.localizedDescription,error:true) }
            return
        }
        if var layer = selectedLayer, layer.hasPointRig || layer.hasPointKeys || layer.hasSmartShapes || layer.hasCurvers || layer.art?.hasLiquidShapes == true || layer.art?.hasInk == true || layer.art?.hasPointLabels == true {
            guard pointMode == .move, let ref = selectedPoint,
                  let shape = VectorPointPose(layer: layer, pose: pose),
                  let local = shape.localTarget(world + pointGrabOffset, for: ref),
                  let old = PointEditing.points(in: shape.local).first(where: { $0.ref == ref }),
                  old.position.distance(to: local) > 0.00001 else { return }
            let t = currentTime
            do {
                let easing = layer.pointAnimation?.key(at: t)?.easing ?? .easeInOut
                let keyed = layer.hasPointKeys
                // Reuse the welded-seam implementation for static operands;
                // temporary keys never enter the project or undo history.
                if keyed && correctPointPoseLayer == layer.id {
                    try layer.correctAllPointPoses(ref,to:local,at:t)
                } else {
                    try layer.keyPoint(ref, to: local, at: t, easing: easing)
                    if layer.art?.hasLiquidShapes == true { _ = try layer.vectorArt(at: t)?.resolvingLiquidShapes() }
                    if !keyed { layer.bakePointShape(at: t) }
                }
                mutate(label: "拖动节点 · " + layer.name) { p in
                    if let i = p.layerIndex(layer.id) { p.layers[i] = layer }
                }
            } catch {
                selectedPoint = nil
                showToast(error.localizedDescription, error: true)
            }
            return
        }
        guard let ref = selectedPoint, ref.role != .controlIn, ref.role != .controlOut else {
            // Handles: dragging directly
            guard let ref = selectedPoint else { return }
            mutate { p in
                guard case .layer(let id) = self.selection, let i = p.layerIndex(id), p.layers[i].art != nil else { return }
                PointEditing.move(ref, in: &p.layers[i].art!, to: world, moveHandles: false)
                p.layers[i].bounds = p.layers[i].art?.bounds ?? p.layers[i].bounds
            }
            return
        }
        mutate { p in
            guard case .layer(let id) = self.selection, let i = p.layerIndex(id), p.layers[i].art != nil else { return }
            PointEditing.move(ref, in: &p.layers[i].art!, to: world, moveHandles: true)
            p.layers[i].bounds = p.layers[i].art?.bounds ?? p.layers[i].bounds
            p.layers[i].pivot = p.layers[i].art?.bounds.center ?? p.layers[i].pivot
        }
    }

    func toggleClosePath() {
        if selectedLayer?.art?.shapes.first?.hasPointLabels == true {
            showToast("请先解除这一笔的节点联动、恢复隐藏锚点，再改变闭合状态。",error:true)
            return
        }
        if selectedLayer?.hasPointRig == true {
            showToast("请先在属性中解除逐点绑定，再改变路径闭合状态。",error:true)
            return
        }
        if selectedLayer?.art?.hasInk == true {
            showToast("请先清除线型，再改变路径闭合状态。", error: true)
            return
        }
        if selectedLayer?.art?.hasLiquidShapes == true {
            showToast("液态合成需要闭合路径。请先恢复普通形状。", error: true)
            return
        }
        if selectedLayer?.hasSmartShapes == true {
            showToast("请先在骨骼面板移除智能修形，再改变路径闭合状态。", error: true)
            return
        }
        if selectedLayer?.hasPointKeys == true {
            showToast("请先在属性中烘焙当前形状，再改变路径闭合状态。", error: true)
            return
        }
        guard case .layer(let id) = selection, let i = project.layerIndex(id), var art = project.layers[i].art, !art.shapes.isEmpty else { return }
        if case .close = art.shapes[0].commands.last {
            art.shapes[0].commands.removeLast()
        } else {
            art.shapes[0].commands.append(.close)
        }
        mutate { p in p.layers[i].art = art; p.layers[i].bounds = art.bounds }
    }

    // MARK: - Constraints / markers / bezier

    func setConstraint(bone: Bone, minDeg: Double?, maxDeg: Double?) {
        mutate { p in
            guard let i = p.boneIndex(bone.id) else { return }
            if let a = minDeg, let b = maxDeg { p.bones[i].constraints = AngleConstraint(minDeg: a, maxDeg: b) }
            else { p.bones[i].constraints = nil }
        }
    }

    func setConstraintMin(bone: Bone, value: Double) {
        guard let c = bone.constraints else { return }
        setConstraint(bone: bone, minDeg: Swift.min(value, c.maxDeg), maxDeg: c.maxDeg)
    }

    func setConstraintMax(bone: Bone, value: Double) {
        guard let c = bone.constraints else { return }
        setConstraint(bone: bone, minDeg: c.minDeg, maxDeg: Swift.max(value, c.minDeg))
    }

    func setKeyBezier(bone: UUID, key: BoneProperty, keyID: UUID, cp1: Vec2, cp2: Vec2) {
        mutate { p in
            guard let i = p.boneIndex(bone) else { return }
            p.bones[i].anim[key].update(id: keyID, easing: .bezier)
            for k in p.bones[i].anim[key].keys.indices where p.bones[i].anim[key].keys[k].id == keyID {
                p.bones[i].anim[key].keys[k].cp1 = cp1
                p.bones[i].anim[key].keys[k].cp2 = cp2
            }
        }
    }

    func addMarkerAtPlayhead() {
        let names = ["起", "预备", "冲击", "跟随", "结束"]
        let name = project.markersList.count < names.count ? names[project.markersList.count] : "标记 \(project.markersList.count + 1)"
        mutate { $0.addMarker(time: currentTime, name: name) }
        selectedMarker = project.sortedMarkers.first { abs($0.time - currentTime) <= 1e-8 }?.id
        showToast("已添加标记 @\(String(format: "%.2f", currentTime))s")
    }

    func deleteSelectedMarker() {
        guard let id = selectedMarker else { return }
        mutate { $0.removeMarker(id: id) }
        selectedMarker = nil
    }

    func setWind(_ bone: Bone, _ value: Double) {
        mutate { p in
            guard let i = p.boneIndex(bone.id), var d = p.bones[i].dynamics else { return }
            d.wind = max(0, value)
            p.bones[i].dynamics = d
        }
    }

    func setFloor(_ bone: Bone, _ y: Double?) {
        mutate { p in
            guard let i = p.boneIndex(bone.id), var d = p.bones[i].dynamics else { return }
            d.floorY = y
            p.bones[i].dynamics = d
        }
    }

    /// Builds a heuristic skeleton for every renderable, unbound layer (LLM SVG parts, PSD layers).
    func autoRigLooseParts() {
        let loose = project.layers.filter { $0.isRenderable && $0.boundBoneIDs.isEmpty && $0.kind != .particle }.map { $0.id }
        guard !loose.isEmpty else { showToast("没有未绑定的图层", error: true); return }
        let n = AutoRigger.insertRig(parts: loose, into: &project, rootName: project.bones.isEmpty ? "hips" : "auto_\(project.bones.count)")
        changed()
        showToast(n > 0 ? "已为 \(loose.count) 个图层搭好 \(n) 根骨骼" : "图层太小，无法判断骨架", error: n == 0)
    }

    // MARK: - PSD / image sequence import

    /// The chat attachment button already presented the system picker.
    /// Model requests and the layers menu instead present StudioMediaApproval.
    /// Both paths share the same bounded snapshot, decoder and transaction.
    func importPSD(from url: URL) {
        let epoch = documentEpoch, nonce = revision
        Task {
            do {
                try await importChosenPSD(from:url,epoch:epoch,revision:nonce)
            } catch is CancellationError {} catch {
                guard documentEpoch == epoch else { return }
                showToast((error as? LocalizedError)?.errorDescription ?? "无法完整导入 PSD。",error:true)
            }
        }
    }

    func importSequence(urls: [URL], hold: Int) {
        let epoch = documentEpoch, rate = project.fps, baseClock = project.frameClock
        DiagLog.note("导入", "图片序列 \(urls.count) 张 · 每帧 \(hold) 帧")
        Task {
            let (frames, identities) = await Task.detached(priority: .userInitiated) { () -> ([ImageSequence.Frame], [MediaIdentity?]) in
                let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                var frames: [ImageSequence.Frame] = []
                var identities = [MediaIdentity?]()
                for u in sorted {
                    let accessed = u.startAccessingSecurityScopedResource()
                    defer { if accessed { u.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: u), let img = UIImage(data: data) else { break }
                    let prepared = img.normalized(maxSide: 1400)
                    guard let png = prepared.pngData() else { break }
                    identities.append(PortableMediaFiles.imported(data))
                    frames.append(ImageSequence.Frame(name: u.deletingPathExtension().lastPathComponent, pngBase64: png.base64EncodedString(),
                                                      width: Double(prepared.size.width), height: Double(prepared.size.height)))
                }
                return (frames, identities)
            }.value
            guard documentEpoch == epoch, !Task.isCancelled else { return }
            guard frames.count == urls.count, !frames.isEmpty else {
                showToast("图片序列未完整读取。为保留全部曝光的时间，未导入。", error: true)
                return
            }
            guard baseClock == project.frameClock else {
                showToast("工程帧率已变更，请重新导入。", error: true)
                return
            }
            var candidate = project
            guard let sequence = ImageSequence.build(project: &candidate, frames: frames, fps: rate,
                                                      hold: max(1, hold), name: "sequence") else {
                showToast("无法建立图片序列。", error: true)
                return
            }
            for (id, identity) in zip(sequence.childIDs, identities) {
                if let i = candidate.layerIndex(id) { candidate.layers[i].externalMedia = identity }
            }
            mutate(label: "导入图片序列") { $0 = candidate }
            selection = .layer(sequence.id)
            showToast("已导入 \(frames.count) 帧序列（每帧停 \(max(1, hold)) 帧）")
        }
    }
}
