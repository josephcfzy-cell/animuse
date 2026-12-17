import SwiftUI

/// A single rest-space snapshot, bounded to one layer. Panning, zooming,
/// rotating or playing frames must not rebuild the skinning grid each time.
private final class WeightDotCache {
    struct Key: Equatable {
        let document: UUID
        let revision: Int
        let layer: UUID
        let heatMap: Bool
        let focus: UUID?
    }
    struct Dot {
        let world: Vec2
        let color: Color
    }
    private var key: Key?
    private var dots: [Dot] = []

    func snapshot(for key: Key, build: () -> [Dot]) -> [Dot] {
        if key != self.key {
            dots = build()
            self.key = key
        }
        return dots
    }
}

/// Bone / selection overlay drawn in SwiftUI on top of the Metal canvas. Also owns the canvas gestures.
struct CanvasOverlay: View {
    @EnvironmentObject var vm: AppModel
    let size: CGSize
    @State private var pinchBase: Double = 1
    @State private var pinchActive = false
    @State private var rotationActive = false
    @State private var rotationBase = 0.0
    @State private var weightCache = WeightDotCache()

    var body: some View {
        let pose = vm.canvasPose
        let st = vm.viewState(pose: pose, size: size)
        let dots: [WeightDotCache.Dot] = vm.project.isPerspectiveCamera ? [] : weightDots(pose: pose)
        Canvas { ctx, _ in
            draw(in: &ctx, pose: pose, st: st, dots: dots)
        }
        .contentShape(Rectangle())
        .gesture(dragGesture, including: brushSurface ? .subviews : .all)
        .overlay {
            if brushSurface {
                VectorBrushInput(model:vm)
            }
        }
        .simultaneousGesture(magnify)
        .simultaneousGesture(rotateGesture)
        .onTapGesture(count: 2) { vm.fitView() }
        .accessibilityElement()
        .accessibilityLabel("动画画布")
        .accessibilityValue(vm.tool.title + String(format: "，%.0f%%", vm.viewZoom * 100))
        .accessibilityAction(named: "适合画布") { vm.fitView() }
        .accessibilityAdjustableAction { direction in
            let center = Vec2(size.width / 2, size.height / 2)
            switch direction {
            case .increment: vm.zoom(by: 1.25, anchorScreen: center, size: size)
            case .decrement: vm.zoom(by: 0.8, anchorScreen: center, size: size)
            @unknown default: break
            }
        }
        .onAppear { vm.canvasSize = size }
        .onChange(of: size) { _, new in vm.canvasSize = new }
    }

    private var brushSurface: Bool {
        vm.tool == .draw && !vm.project.isPerspectiveCamera
    }

    // MARK: Drawing

    private func draw(in ctx: inout GraphicsContext, pose: Pose, st: AppModel.ViewState, dots: [WeightDotCache.Dot]) {
        let project = vm.project
        // Transform all four corners. Two opposite points do not define a
        // rotated stage, and a translucent stage fill would tint the artwork.
        let corners = [Vec2.zero, Vec2(project.canvasWidth, 0),
                       Vec2(project.canvasWidth, project.canvasHeight), Vec2(0, project.canvasHeight)]
        var stage = Path()
        for (i, world) in corners.enumerated() {
            let film = project.isPerspectiveCamera
                ? pose.camera.center + (world - vm.canvasCenter) / max(0.01, pose.camera.zoom) : world
            let point = st.screen(fromWorld: film)
            let p = CGPoint(x: point.x, y: point.y)
            if i == 0 { stage.move(to: p) } else { stage.addLine(to: p) }
        }
        stage.closeSubpath()
        ctx.stroke(stage, with: .color(Color.white.opacity(0.35)), lineWidth: 1)

        if project.isPerspectiveCamera && !vm.isPlaying {
            let notice = Text(vm.usePointGuide ? "三维取景 · 投影节点吸附" : "三维取景 · 点选图层 · 关闭三维后绘制")
                .font(.caption2).foregroundColor(.white)
            ctx.draw(notice, at: CGPoint(x: size.width * 0.5, y: 14))
        }

        // Selected layer bounds
        if case .layer(let lid) = vm.selection, let layer = project.layer(lid), !pose.inactiveRigLayers.contains(lid) {
            let bounds = layer.posedDrawingBounds(pose)
            var corners = [Vec2(bounds.minX, bounds.minY), Vec2(bounds.maxX, bounds.minY),
                           Vec2(bounds.maxX, bounds.maxY), Vec2(bounds.minX, bounds.maxY)]
            if let m = pose.layerTransform[lid] { corners = corners.map { m.apply($0) } }
            var pivotPoint = (pose.layerTransform[lid] ?? .identity).apply(layer.pivot)
            if let lens = pose.depthPlanes?[lid]?.pinhole {
                corners = corners.compactMap { lens.screen($0) }
                guard corners.count == 4, let projectedPivot = lens.screen(pivotPoint) else {
                    if vm.usePointGuide { drawToolOverlay(in:&ctx,st:st,dots:[]) }
                    return
                }
                pivotPoint = projectedPivot
            }
            let pts = corners.map { st.screen(fromWorld: $0) }
            var path = Path()
            for (i, p) in pts.enumerated() {
                let cg = CGPoint(x: p.x, y: p.y)
                if i == 0 { path.move(to: cg) } else { path.addLine(to: cg) }
            }
            path.closeSubpath()
            ctx.stroke(path, with: .color(Theme.accent.opacity(0.9)), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            let pivot = st.screen(fromWorld: pivotPoint)
            let pr = CGRect(x: pivot.x - 4, y: pivot.y - 4, width: 8, height: 8)
            ctx.fill(Path(ellipseIn: pr), with: .color(Theme.accent))
        }

        // A bone can affect drawings at several depths. Never overlay a flat
        // manipulator on a different projected target.
        if project.isPerspectiveCamera {
            if vm.usePointGuide { drawToolOverlay(in:&ctx,st:st,dots:[]) }
            return
        }
        if vm.showBones { drawBones(in: &ctx, pose: pose, st: st) }
        // Hiding the rig must not hide the current brush stroke or path handles.
        if (vm.tool == .weight || vm.tool == .points),
           let id = vm.selection.layerID, pose.inactiveRigLayers.contains(id) { return }
        drawToolOverlay(in: &ctx, st: st, dots: dots)
    }

    private func drawBones(in ctx: inout GraphicsContext, pose: Pose, st: AppModel.ViewState) {
        let project = vm.project
        // Bones (parents first so children draw on top)
        for bone in project.orderedBones where !pose.inactiveBoneIDs.contains(bone.id) && !bone.tags.contains("local-rig:anchor") && !bone.tags.contains("rig:editor-hidden") {
            let selected = vm.selection.boneID == bone.id
            let head = st.screen(fromWorld: pose.boneHead(bone))
            let tail = st.screen(fromWorld: pose.boneTail(bone))
            let color = Theme.bone(bone.colorHex)
            var line = Path()
            line.move(to: CGPoint(x: head.x, y: head.y))
            line.addLine(to: CGPoint(x: tail.x, y: tail.y))
            ctx.stroke(line, with: .color(Color.black.opacity(0.35)), lineWidth: selected ? 6 : 4.5)
            ctx.stroke(line, with: .color(color), lineWidth: selected ? 3.5 : 2.5)
            let r: Double = selected ? 9 : 6.5
            ctx.fill(Path(ellipseIn: CGRect(x: head.x - r, y: head.y - r, width: r * 2, height: r * 2)), with: .color(color))
            ctx.stroke(Path(ellipseIn: CGRect(x: head.x - r, y: head.y - r, width: r * 2, height: r * 2)),
                       with: .color(selected ? .white : Color.black.opacity(0.6)), lineWidth: selected ? 2 : 1)
            ctx.fill(Path(ellipseIn: CGRect(x: tail.x - 3, y: tail.y - 3, width: 6, height: 6)), with: .color(Color.white.opacity(selected ? 0.95 : 0.6)))
            if selected || bone.controlLabel != nil {
                ctx.draw(Text(bone.controlLabel ?? bone.name).font(.caption2.weight(.semibold)).foregroundColor(selected ? Theme.accent : color),
                         at: CGPoint(x: head.x + 12, y: head.y - 12))
            }
        }
        if let tip = vm.selectedBone, tip.ikChain != nil, tip.ikTargets(at:pose.time).count > 1,
           let goal = pose.ikGoal(tip) {
            let g = st.screen(fromWorld:goal)
            let r = 9.0
            ctx.stroke(Path(ellipseIn:CGRect(x:g.x-r,y:g.y-r,width:r*2,height:r*2)),
                       with:.color(Theme.accent),style:StrokeStyle(lineWidth:2,dash:[2,3]))
        }
        // Bone being dragged in IK mode: show target
        if vm.tool == .ik, vm.inputActive, case .bone(let id) = vm.selection, let b = project.bone(id),
           !pose.inactiveBoneIDs.contains(id) {
            let tail = st.screen(fromWorld: pose.boneTail(b))
            ctx.stroke(Path(ellipseIn: CGRect(x: tail.x - 12, y: tail.y - 12, width: 24, height: 24)),
                       with: .color(Theme.accent.opacity(0.6)), lineWidth: 1.5)
        }
    }

    /// Freehand preview, mesh vertices with dominant bone colour, and editable path points.
    private func drawToolOverlay(in ctx: inout GraphicsContext, st: AppModel.ViewState, dots: [WeightDotCache.Dot]) {
        let drawingGrid = vm.tool == .draw ? (vm.inputActive ? vm.activeDrawingGuide : vm.drawingGuide).grid : nil
        let workspaceGrid = (vm.inputActive ? vm.activeCanvasSnap : vm.canvasSnapForStage).spacing
        let toWorld = vm.usePointGuide ? CanvasSnap.gridToWorld(vm.canvasPose) : AffineTransform.identity
        if let g = drawingGrid ?? workspaceGrid, g * st.scale * toWorld.scaleX >= 6 {
            let w = vm.project.canvasWidth, h = vm.project.canvasHeight
            if w.isFinite, h.isFinite, w >= 0, h >= 0, w/g+h/g < 400 {
                var path = Path()
                func line(_ a: Vec2, _ b: Vec2) {
                    let p = st.screen(fromWorld:toWorld.apply(a)), q = st.screen(fromWorld:toWorld.apply(b))
                    path.move(to: CGPoint(x:p.x,y:p.y)); path.addLine(to: CGPoint(x:q.x,y:q.y))
                }
                for x in stride(from: 0.0, through: w, by: g) { line(Vec2(x,0),Vec2(x,h)) }
                for y in stride(from: 0.0, through: h, by: g) { line(Vec2(0,y),Vec2(w,y)) }
                ctx.stroke(path, with: .color(Theme.blue.opacity(0.22)), lineWidth: 0.6)
            }
        }
        if vm.tool == .draw, let touch = vm.vectorTouch, !vm.strokePoints.isEmpty {
            if let source = try? touch.recipe.preview(points:vm.strokePoints,pressure:vm.strokeForces),
               let art = try? source.drawingSlots(at:0).painted {
                let m = AffineTransform.translation(st.screen(fromWorld:.zero))
                    * .rotation(radians:st.rotation) * .scale(st.scale,st.scale)
                var view = art.transformed(by:m)
                for i in view.shapes.indices { view.shapes[i].strokeWidth *= st.scale }
                VectorBrushPreview.draw(view, erasing:touch.recipe.tip == .eraser, in:&ctx)
            } else {
                ctx.draw(Text("请分笔或调大间距").font(.caption).foregroundColor(.red),
                         at: CGPoint(x:size.width/2,y:24))
            }
        } else if vm.tool == .draw, vm.strokePoints.count > 1,
                  let shape = try? vm.legacyStrokeShape(),
                  let art = try? VectorArt(shapes:[shape]).drawingSlots(at:0).painted {
            let m = AffineTransform.translation(st.screen(fromWorld:.zero))
                * .rotation(radians:st.rotation) * .scale(st.scale,st.scale)
            var view = art.transformed(by:m)
            for i in view.shapes.indices { view.shapes[i].strokeWidth *= st.scale }
            VectorBrushPreview.draw(view, erasing:false, in:&ctx)
        }
        for dot in dots {
            let p = st.screen(fromWorld: dot.world)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(dot.color))
        }
        if vm.tool == .points {
            let points = vm.editablePoints()
            let byID = Dictionary(uniqueKeysWithValues:points.map { ($0.ref,$0.position) })
            for ap in points {
                let p = st.screen(fromWorld: ap.position)
                let selected = vm.selectedPoint == ap.ref
                if ap.ref.role != .anchor, let owner = byID[CanvasSnap.PointStage.guide(ap.ref)] {
                    let point = st.screen(fromWorld:owner)
                    let anchor = CGPoint(x:point.x,y:point.y)
                    var line = Path(); line.move(to: anchor); line.addLine(to: CGPoint(x: p.x, y: p.y))
                    ctx.stroke(line, with: .color(Theme.secondary.opacity(0.8)), lineWidth: 1)
                    ctx.fill(Path(CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(selected ? Theme.accent : Theme.blue))
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(selected ? Theme.accent : Theme.text))
                }
            }
            if let snap = vm.pointSnapDrag, let target = snap.target, vm.usePointGuide,
               snap.layer == vm.selection.layerID, snap.revision == vm.revision, snap.epoch == vm.documentEpoch,
               snap.playhead == vm.currentTime {
                let source = snap.preset.angleDegrees == nil ? snap.hit.position :
                    (byID[CanvasSnap.PointStage.guide(snap.hit.ref)] ?? snap.hit.position)
                let a = st.screen(fromWorld:source), b = st.screen(fromWorld:target)
                var guide = Path()
                guide.move(to:CGPoint(x:a.x,y:a.y)); guide.addLine(to:CGPoint(x:b.x,y:b.y))
                ctx.stroke(guide,with:.color(.orange),style:StrokeStyle(lineWidth:1.4,dash:[4,3]))
                var cross = Path()
                cross.move(to:CGPoint(x:b.x-10,y:b.y)); cross.addLine(to:CGPoint(x:b.x+10,y:b.y))
                cross.move(to:CGPoint(x:b.x,y:b.y-10)); cross.addLine(to:CGPoint(x:b.x,y:b.y+10))
                ctx.stroke(cross,with:.color(.black.opacity(0.65)),lineWidth:4)
                ctx.stroke(cross,with:.color(.orange),lineWidth:2)
                let q = snap.stage.toWorld.inverted.apply(target)
                let label = String(format:"%.1f, %.1f",q.x,q.y)
                ctx.draw(Text(label).font(.caption.monospacedDigit()).foregroundColor(.orange),
                         at:CGPoint(x:b.x,y:b.y-23))
            }
        }
    }

    /// Use the same grid, palette and normalized painted weights as the renderer.
    /// The old heat map calculated automatic weights twice per unpainted vertex
    /// and treated a missing entry in a painted vertex as its automatic weight.
    private func weightDots(pose: Pose) -> [WeightDotCache.Dot] {
        guard vm.tool == .weight, let layer = vm.selectedLayerForWeights,
              !pose.inactiveRigLayers.contains(layer.id) else { return [] }
        let key = WeightDotCache.Key(document: vm.documentEpoch, revision: vm.revision, layer: layer.id,
                                     heatMap: vm.weightHeatMap, focus: vm.weightBoneID)
        return weightCache.snapshot(for: key) { buildWeightDots(layer: layer, pose: pose) }
    }

    private func buildWeightDots(layer: Layer, pose: Pose) -> [WeightDotCache.Dot] {
        let bones = layer.boundBoneIDs
        let spec = layer.meshSpec()
        let lengths = Dictionary(vm.project.bones.map { ($0.id, $0.length) }, uniquingKeysWith: { first, _ in first })
        let mesh = MeshBuilder.build(bounds: spec.bounds, columns: spec.columns, rows: spec.rows,
                                     bones: bones, mode: layer.bindingMode, rest: pose.boneRest,
                                     lengths: lengths, overrides: layer.weightOverrides)
        let focus = vm.weightBoneID.flatMap { bones.contains($0) ? $0 : nil } ?? bones.first
        let palette = bones.map { id in
            vm.project.bone(id).map { Theme.bone($0.colorHex) } ?? Theme.secondary
        }
        return mesh.vertices.map { vertex in
            let color: Color
            if vm.weightHeatMap, let focus {
                var value = 0.0
                for (slot, weight) in zip(vertex.boneIndex, vertex.boneWeight)
                    where bones.indices.contains(slot) && bones[slot] == focus {
                    value += weight
                }
                value = max(0, min(1, value))
                color = Color(red: min(1, value * 2), green: 1 - abs(value - 0.5) * 2, blue: max(0, 1 - value * 2))
            } else if let i = vertex.boneWeight.indices.max(by: { vertex.boneWeight[$0] < vertex.boneWeight[$1] }),
                      vertex.boneWeight[i] > 0, palette.indices.contains(vertex.boneIndex[i]) {
                color = palette[vertex.boneIndex[i]]
            } else {
                color = Theme.secondary
            }
            return WeightDotCache.Dot(world: vertex.position, color: color)
        }
    }

    // MARK: Gestures

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { v in
                guard !pinchActive, !rotationActive else { return }
                if vm.project.isPerspectiveCamera, vm.tool != .pan, !vm.usePointGuide { return }
                if vm.tool.isPaintTool {
                    if !vm.inputActive {
                        vm.toolBegan(at: Vec2(v.startLocation.x, v.startLocation.y), size: size)
                    }
                    vm.toolChanged(at: Vec2(v.location.x, v.location.y), size: size)
                    return
                }
                if !vm.inputActive {
                    vm.dragBegan(at: Vec2(v.startLocation.x, v.startLocation.y), size: size)
                }
                vm.dragChanged(at: Vec2(v.location.x, v.location.y))
            }
            .onEnded { v in
                if vm.pointSnapDrag != nil && (pinchActive || rotationActive || !vm.usePointGuide) {
                    vm.pointSnapDrag = nil; vm.selectedPoint = nil; vm.inputActive = false; return
                }
                if vm.project.isPerspectiveCamera, vm.tool != .pan, !vm.usePointGuide {
                    guard !pinchActive, !rotationActive, !vm.isPlaying,
                          hypot(v.translation.width, v.translation.height) < 6 else { return }
                    let pose = vm.pose
                    let view = vm.viewState(pose: pose, size: size)
                    let point = view.world(fromScreen: Vec2(v.location.x, v.location.y))
                    if let id = pose.perspectiveLayer(at: point, in: vm.project) { vm.selection = .layer(id) }
                    return
                }
                if vm.tool.isPaintTool { vm.toolEnded() } else { vm.dragEnded() }
            }
    }

    private func cancelPointGuide() {
        if vm.tool == .draw && vm.inputActive { vm.cancelVectorStroke() }
        if vm.usePointGuide && vm.inputActive {
            vm.pointSnapDrag = nil; vm.selectedPoint = nil; vm.inputActive = false
        }
    }

    /// Two-finger twist rotates the canvas (simultaneous with pinch and drag).
    private var rotateGesture: some Gesture {
        RotationGesture()
            .onChanged { r in
                if !rotationActive { cancelPointGuide(); rotationActive = true; rotationBase = vm.viewRotation }
                vm.viewRotation = rotationBase + Double(r.radians)
            }
            .onEnded { _ in rotationActive = false }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if !pinchActive { cancelPointGuide(); pinchActive = true; pinchBase = vm.viewZoom }
                vm.pinch(base: pinchBase, factor: v.magnification, anchor: Vec2(v.startLocation.x, v.startLocation.y), size: size)
            }
            .onEnded { _ in pinchActive = false }
    }
}
