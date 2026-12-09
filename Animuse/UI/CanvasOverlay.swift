import SwiftUI

/// Bone / selection overlay drawn in SwiftUI on top of the Metal canvas. Also owns the canvas gestures.
struct CanvasOverlay: View {
    @EnvironmentObject var vm: AppModel
    let size: CGSize
    @State private var pinchBase: Double = 1
    @State private var pinchActive = false
    @State private var rotationActive = false
    @State private var rotationBase = 0.0
    @State private var strokeForce: Double = 1

    var body: some View {
        let pose = vm.pose
        let st = vm.viewState(pose: pose, size: size)
        Canvas { ctx, _ in
            draw(in: &ctx, pose: pose, st: st)
        }
        .contentShape(Rectangle())
        .gesture(dragGesture)
        .simultaneousGesture(magnify)
        .simultaneousGesture(rotateGesture)
        .onTapGesture(count: 2) { vm.fitView() }
        .onAppear { vm.canvasSize = size }
        .onChange(of: size) { _, new in vm.canvasSize = new }
    }

    // MARK: Drawing

    private func draw(in ctx: inout GraphicsContext, pose: Pose, st: AppModel.ViewState) {
        let project = vm.project
        // Stage frame
        let tl = st.screen(fromWorld: Vec2(0, 0))
        let br = st.screen(fromWorld: Vec2(project.canvasWidth, project.canvasHeight))
        let stage = CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)
        ctx.fill(Path(stage), with: .color(Color.white.opacity(0.03)))
        ctx.stroke(Path(stage), with: .color(Color.white.opacity(0.25)), lineWidth: 1)

        // Selected layer bounds
        if case .layer(let lid) = vm.selection, let layer = project.layer(lid) {
            var corners = [Vec2(layer.bounds.minX, layer.bounds.minY), Vec2(layer.bounds.maxX, layer.bounds.minY),
                           Vec2(layer.bounds.maxX, layer.bounds.maxY), Vec2(layer.bounds.minX, layer.bounds.maxY)]
            if let m = pose.layerTransform[lid] { corners = corners.map { m.apply($0) } }
            let pts = corners.map { st.screen(fromWorld: $0) }
            var path = Path()
            for (i, p) in pts.enumerated() {
                let cg = CGPoint(x: p.x, y: p.y)
                if i == 0 { path.move(to: cg) } else { path.addLine(to: cg) }
            }
            path.closeSubpath()
            ctx.stroke(path, with: .color(Theme.accent.opacity(0.9)), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            let pivot = st.screen(fromWorld: (pose.layerTransform[lid] ?? .identity).apply(layer.pivot))
            let pr = CGRect(x: pivot.x - 4, y: pivot.y - 4, width: 8, height: 8)
            ctx.fill(Path(ellipseIn: pr), with: .color(Theme.accent))
        }

        guard vm.showBones else { return }
        // Bones (parents first so children draw on top)
        for bone in project.orderedBones {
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
            if selected {
                ctx.draw(Text(bone.name).font(.caption2.weight(.semibold)).foregroundColor(Theme.accent),
                         at: CGPoint(x: head.x + 12, y: head.y - 12))
            }
        }
        // Bone being dragged in IK mode: show target
        if vm.tool == .ik, vm.inputActive, case .bone(let id) = vm.selection, let b = project.bone(id) {
            let tail = st.screen(fromWorld: pose.boneTail(b))
            ctx.stroke(Path(ellipseIn: CGRect(x: tail.x - 12, y: tail.y - 12, width: 24, height: 24)),
                       with: .color(Theme.accent.opacity(0.6)), lineWidth: 1.5)
        }
        drawToolOverlay(in: &ctx, st: st)
    }

    /// Freehand preview, mesh vertices with dominant bone colour, and editable path points.
    private func drawToolOverlay(in ctx: inout GraphicsContext, st: AppModel.ViewState) {
        if vm.tool == .draw, vm.strokePoints.count > 1 {
            var path = Path()
            for (i, w) in vm.strokePoints.enumerated() {
                let p = st.screen(fromWorld: w)
                if i == 0 { path.move(to: CGPoint(x: p.x, y: p.y)) } else { path.addLine(to: CGPoint(x: p.x, y: p.y)) }
            }
            ctx.stroke(path, with: .color(Color(hexString: vm.brushColor)), lineWidth: max(1, vm.brushWidth * st.scale))
        }
        if vm.tool == .weight, let layer = vm.selectedLayerForWeights {
            let (positions, _) = vm.meshVertices(for: layer)
            let over = layer.weightOverrides ?? [:]
            let bones = layer.boundBoneIDs
            let P = vm.pose
            let rest = P.boneRest
            let lengths = Dictionary(uniqueKeysWithValues: vm.project.bones.map { ($0.id, $0.length) })
            for (i, w) in positions.enumerated() {
                let p = st.screen(fromWorld: w)
                let dom: UUID?
                if let o = over[i], let top = o.max(by: { $0.value < $1.value }) { dom = top.key }
                else {
                    let auto = MeshBuilder.weights(for: w, bones: bones, mode: layer.bindingMode, rest: rest, lengths: lengths)
                    dom = auto.w.indices.max(by: { auto.w[$0] < auto.w[$1] }).flatMap { auto.w[$0] > 0 ? bones[auto.idx[$0]] : nil }
                }
                let color: Color
                if vm.weightHeatMap, let focus = vm.weightBoneID.flatMap({ id in layer.boundBoneIDs.contains(id) ? id : nil }) ?? layer.boundBoneIDs.first {
                    // Heat: how much of this vertex belongs to the focused bone (blue 0 → red 1).
                    let value: Double = (over[i].flatMap { $0[focus] }) ?? {
                        let auto = MeshBuilder.weights(for: w, bones: bones, mode: layer.bindingMode, rest: rest, lengths: lengths)
                        var sum = 0.0
                        for (k, idx) in auto.idx.enumerated() where bones[idx] == focus { sum += auto.w[k] }
                        return sum
                    }()
                    color = Color(red: min(1, value * 2), green: 1 - Double(abs(value - 0.5) * 2), blue: max(0, 1 - value * 2))
                } else {
                    color = dom.flatMap { vm.project.bone($0) }.map { Theme.bone($0.colorHex) } ?? Theme.secondary
                }
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(color))
            }
        }
        if vm.tool == .points, vm.editableArt != nil {
            for ap in vm.editablePoints() {
                let p = st.screen(fromWorld: ap.position)
                let selected = vm.selectedPoint == ap.ref
                if ap.ref.role != .anchor, let anchor = anchorFor(ap.ref, st: st) {
                    var line = Path(); line.move(to: anchor); line.addLine(to: CGPoint(x: p.x, y: p.y))
                    ctx.stroke(line, with: .color(Theme.secondary.opacity(0.8)), lineWidth: 1)
                    ctx.fill(Path(CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(selected ? Theme.accent : Theme.blue))
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(selected ? Theme.accent : Theme.text))
                }
            }
        }
    }

    private func anchorFor(_ ref: PointRef, st: AppModel.ViewState) -> CGPoint? {
        guard let art = vm.editableArt, art.shapes.indices.contains(ref.shape) else { return nil }
        let cmds = art.shapes[ref.shape].commands
        guard cmds.indices.contains(ref.command) else { return nil }
        let anchorPos: Vec2? = {
            switch cmds[ref.command] {
            case .cubic(_, _, let p), .quad(_, let p): return p
            default: return nil
            }
        }()
        guard let a = anchorPos else { return nil }
        let p = st.screen(fromWorld: a)
        return CGPoint(x: p.x, y: p.y)
    }

    // MARK: Gestures

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { v in
                guard !pinchActive, !rotationActive else { return }
                if vm.tool.isPaintTool {
                    if !vm.inputActive {
                        vm.toolBegan(at: Vec2(v.startLocation.x, v.startLocation.y), size: size, force: Double(v.force))
                    }
                    vm.toolChanged(at: Vec2(v.location.x, v.location.y), size: size, force: Double(v.force))
                    return
                }
                if !vm.inputActive {
                    vm.dragBegan(at: Vec2(v.startLocation.x, v.startLocation.y), size: size)
                }
                vm.dragChanged(at: Vec2(v.location.x, v.location.y))
            }
            .onEnded { _ in
                if vm.tool.isPaintTool { vm.toolEnded() } else { vm.dragEnded() }
            }
    }

    /// Two-finger twist rotates the canvas (simultaneous with pinch and drag).
    private var rotateGesture: some Gesture {
        RotationGesture()
            .onChanged { r in
                if !rotationActive { rotationActive = true; rotationBase = vm.viewRotation }
                vm.viewRotation = rotationBase + Double(r.radians)
            }
            .onEnded { _ in rotationActive = false }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if !pinchActive { pinchActive = true; pinchBase = vm.viewZoom }
                vm.pinch(base: pinchBase, factor: v.magnification, anchor: Vec2(v.location.x, v.location.y), size: size)
            }
            .onEnded { _ in pinchActive = false }
    }
}
