import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    // MARK: - Tool dispatch

    func toolBegan(at p: Vec2, size: CGSize, force: Double = 1) {
        forceAtStart = force > 0.05 ? force : 1
        let st = viewState(pose: pose, size: size)
        let world = st.world(fromScreen: p)
        inputActive = true
        switch tool {
        case .draw:
            strokePoints = [world]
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
            if let last = strokePoints.last, last.distance(to: world) < 2 / st.scale { return }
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
        switch tool {
        case .draw:
            finishStroke()
        case .points:
            selectedPoint = nil
        default:
            dragEnded()
        }
        inputActive = false
    }

    // MARK: - Freehand

    private func finishStroke() {
        defer { strokePoints = [] }
        let raw = strokePoints
        guard raw.count >= 2 else { return }
        let pts = PathBuilder.simplify(PathBuilder.decimate(raw, minDistance: 3), tolerance: 2.5)
        guard pts.count >= 2 else { return }
        let cmds = brushSmooth ? PathBuilder.smoothPath(pts, closed: brushFill) : PathBuilder.polygonPath(pts, closed: brushFill)
        let avg = strokeForces.isEmpty ? 1 : strokeForces.reduce(0, +) / Double(strokeForces.count)
        let shape = VectorShape(fillHex: brushFill ? brushColor : "#00000000", strokeHex: brushFill ? HexColor.darker(brushColor, 0.3) : brushColor,
                                strokeWidth: brushWidth * max(0.25, min(2.5, avg)), commands: cmds)
        let art = VectorArt(shapes: [shape])
        if brushAppend, let last = project.layers.last(where: { $0.tags.contains("stroke") }), let i = project.layerIndex(last.id) {
            mutate { p in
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
            mutate { $0.layers.append(layer) }
            selection = .layer(layer.id)
        }
    }

    // MARK: - Weight brush

    var selectedLayerForWeights: Layer? {
        guard case .layer(let id) = selection, let l = project.layer(id), l.isRenderable, l.kind != .particle, !l.boundBoneIDs.isEmpty else { return nil }
        return l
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

    /// Auto weight the whole layer towards the chosen bone over a vertical band (AI uses the same path).
    func paintBand(_ bone: UUID, from f0: Double, to f1: Double) {
        guard let layer = selectedLayerForWeights, let i = project.layerIndex(layer.id) else { return }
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
        mutate { p in p.layers[i].particle = ps }
    }

    // MARK: - Point editing

    var editableArt: VectorArt? {
        guard case .layer(let id) = selection, let l = project.layer(id), l.kind == .vector, let art = l.art else { return nil }
        return art
    }

    func editablePoints() -> [ArtPoint] { editableArt.map { PointEditing.points(in: $0) } ?? [] }

    private func beginPointEdit(at world: Vec2, tolerance: Double) {
        guard case .layer(let id) = selection, let l = project.layer(id), l.kind == .vector, let art = l.art else { return }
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
        selectedMarker = project.sortedMarkers.first { abs($0.time - currentTime) < 1.0 / 30.0 }?.id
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

    func importPSD(from url: URL) {
        Task { await importPSDAsync(url) }
    }

    private func importPSDAsync(_ url: URL) async {
        DiagLog.note("导入", "PSD \(url.lastPathComponent)")
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        struct Parsed { var layers: [Layer]; var union: Rect; var assets: [Asset] }
        let parsed: Parsed? = await Task.detached(priority: .userInitiated) { () -> Parsed? in
            do {
                let data = try Data(contentsOf: url)
                let layers = try PSDParser.parse(data)
                guard !layers.isEmpty else { return nil }
                var built: [Layer] = []
                var union = Rect.zero
                var assets: [Asset] = []
                var groupIDs: [String: UUID] = [:]
                for psd in layers {
                var parentID: UUID? = nil
                if let adj = psd.adjustment {
                    // Adjustment layers carry no pixels: keep them as hidden group markers so the stack survives.
                    if let g = psd.groupName, groupIDs[g] == nil {
                        let group = Layer(name: g, kind: .group, order: 0, tags: ["psd", "group"])
                        groupIDs[g] = group.id
                        built.append(group)
                    }
                    let marker = Layer(name: "调整: \(psd.name) (\(adj))", kind: .group, parentID: psd.groupName.flatMap { groupIDs[$0] }, order: built.count * 10,
                                       visible: false, tags: ["psd", "adjustment", adj])
                    built.append(marker)
                    continue
                }
                if let g = psd.groupName {
                    if groupIDs[g] == nil {
                        let group = Layer(name: g, kind: .group, order: 0, tags: ["psd", "group"])
                        groupIDs[g] = group.id
                        built.append(group)
                    }
                    parentID = groupIDs[g]
                }
                guard let cg = Self.cgImage(rgba: psd.rgba, width: psd.width, height: psd.height) else { continue }
                let png = UIImage(cgImage: cg).pngData()?.base64EncodedString() ?? ""
                let asset = Asset(name: psd.name, pngBase64: png)
                assets.append(asset)
                let b = Rect(minX: Double(psd.left), minY: Double(psd.top), maxX: Double(psd.left + psd.width), maxY: Double(psd.top + psd.height))
                union = union.union(b)
                var l = Layer(name: psd.name, kind: .image, parentID: parentID, order: built.count * 10, visible: psd.visible, assetID: asset.id, pivot: b.center, bounds: b, tags: ["psd"])
                l.anim.opacity.defaultValue = Double(psd.opacity) / 255
                built.append(l)
            }
                return built.isEmpty ? nil : Parsed(layers: built, union: union, assets: assets)
            } catch {
                return nil
            }
        }.value
        guard let p = parsed else { showToast("PSD 里没有可解码的图层", error: true); return }
        var built = p.layers
        let scale = min(1.0, (project.canvasWidth * 0.9) / max(1, p.union.width), (project.canvasHeight * 0.9) / max(1, p.union.height))
        let offset = Vec2(project.canvasWidth / 2 - p.union.center.x * scale, project.canvasHeight / 2 - p.union.center.y * scale)
        for i in built.indices {
            let b = built[i].bounds
            let nb = Rect(minX: b.minX * scale + offset.x, minY: b.minY * scale + offset.y, maxX: b.maxX * scale + offset.x, maxY: b.maxY * scale + offset.y)
            built[i].bounds = nb
            built[i].pivot = nb.center
        }
        mutate { pr in
            pr.assets.append(contentsOf: p.assets)
            pr.layers.append(contentsOf: built)
        }
        showToast("已导入 PSD：\(built.count) 个图层")
    }

    nonisolated static func cgImage(rgba: [UInt8], width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return nil }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    func importSequence(urls: [URL], hold: Int) {
        DiagLog.note("导入", "图片序列 \(urls.count) 张 · 每帧 \(hold) 帧")
        Task {
            let frames: [ImageSequence.Frame] = await Task.detached(priority: .userInitiated) { () -> [ImageSequence.Frame] in
                let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                var frames: [ImageSequence.Frame] = []
                for u in sorted {
                    let accessed = u.startAccessingSecurityScopedResource()
                    defer { if accessed { u.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: u), let img = UIImage(data: data) else { continue }
                    let prepared = img.normalized(maxSide: 1400)
                    guard let png = prepared.pngData() else { continue }
                    frames.append(ImageSequence.Frame(name: u.deletingPathExtension().lastPathComponent, pngBase64: png.base64EncodedString(),
                                                      width: Double(prepared.size.width), height: Double(prepared.size.height)))
                }
                return frames
            }.value
            guard !frames.isEmpty else { showToast("没有读到图片", error: true); return }
            mutate { p in _ = ImageSequence.build(project: &p, frames: frames, fps: p.fps, hold: max(1, hold), name: "sequence") }
            if let sw = project.layers.last(where: { $0.kind == .switchLayer && $0.tags.contains("sequence") }) { selection = .layer(sw.id) }
            showToast("已导入 \(frames.count) 帧序列（每帧停 \(max(1, hold)) 帧）")
        }
    }
}
