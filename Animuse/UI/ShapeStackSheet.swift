import SwiftUI

struct ShapeStackSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID
    @State private var chosen = Set<Int>()
    @State private var error = ""
    @State private var keyed = false

    var body: some View {
        NavigationStack {
            List {
                if let art = vm.project.layer(layerID)?.art {
                    Section {
                        if let source = vm.project.layer(layerID)?.vectorArt(at:vm.currentTime),
                           let paths = try? ShapePathSelection(source) {
                            NavigationLink("由锚点和路径联选") {
                                ShapeAnchorPicker(art:source, paths:paths, chosen:$chosen,
                                                  seed:vm.selection.layerID == layerID ? vm.selectedPoint : nil)
                            }.accessibilityIdentifier("shapeStack.paths")
                        }
                        Toggle("在当前时间写入排序键", isOn: $keyed)
                            .accessibilityIdentifier("shapeStack.keyed")
                        if art.hasStackKeys {
                            Button("删除当前排序键", role: .destructive) {
                                do {
                                    try vm.removeShapeOrderKey(layerID: layerID, at: vm.currentTime)
                                    error = ""
                                } catch { self.error = error.localizedDescription }
                            }
                            .disabled(!art.shapes.contains { $0.paintOrderTrack?.key(at: vm.currentTime, tolerance: 1e-8) != nil })
                            .accessibilityIdentifier("shapeStack.removeKey")
                        }
                    } footer: {
                        Text("编号从 0 开始，与对话一致。液态形状按组联选；相邻操作保留各组的先后顺序。排序键不更改源编号，下一键前保持不变。")
                    }
                    Section(keyed ? "当前画面 · 靠前的形状在上方" : "源顺序 · 后绘制的形状在上方") {
                        let slots = keyed ? art.drawOrder(at: vm.currentTime) : Array(art.shapes.indices)
                        ForEach(Array(slots.reversed()),id:\.self) { i in
                            Button {
                                if let group = art.painterBlocks.first(where: { $0.contains(i) }) {
                                    if chosen.contains(i) { chosen.subtract(group) }
                                    else { chosen.formUnion(group) }
                                }
                            } label: {
                                HStack {
                                    Image(systemName:chosen.contains(i) ? "checkmark.circle.fill" : "circle")
                                    RoundedRectangle(cornerRadius:3)
                                        .fill(Color(hexString:art.shapes[i].strokeHex ?? art.shapes[i].fillHex))
                                        .frame(width:20,height:16).overlay(RoundedRectangle(cornerRadius:3).stroke(.secondary))
                                    Text("形状 \(i)")
                                    if art.shapes[i].liquidMode != .normal {
                                        Image(systemName: "link").accessibilityLabel("液态组成员")
                                    }
                                    Spacer()
                                    Text("\(art.shapes[i].commands.count) 段").font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityIdentifier("shapeStack.item.\(i)")
                        }
                    }
                    if !error.isEmpty { Text(error).font(.footnote) }
                }
            }
            .navigationTitle("重排矢量形状")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Menu("重排") {
                        ForEach(ShapeStackEdit.Move.allCases) { move in
                            Button(move.title) { apply(move) }
                        }
                    }.disabled(chosen.isEmpty).accessibilityIdentifier("shapeStack.reorder")
                }
            }
        }
        .onAppear { vm.pause(); keyed = vm.project.layer(layerID)?.art?.hasStackKeys == true }
        .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
    }

    private func apply(_ dir: ShapeStackEdit.Move) {
        do { chosen = Set(try vm.reorderVectorShapes(layerID:layerID,selection:chosen.sorted(),move:dir,time:keyed ? vm.currentTime : nil)); error = "" }
        catch { self.error = error.localizedDescription }
    }
}

/// The picker shows editable source paths, including cutters and hidden
/// strokes. The stack itself remains a fallback for overlapping shapes.
private struct ShapeAnchorPicker: View {
    @Environment(\.dismiss) private var dismiss
    let art: VectorArt
    let paths: ShapePathSelection
    @Binding var chosen: Set<Int>
    let seed: PointRef?
    @State private var points = Set<PointRef>()
    @State private var initialized = false

    private var complete: Set<Int> { Set(paths.completeShapes(points)) }
    private var selection: Set<Int> {
        let ready = complete
        return Set(art.painterBlocks.filter { $0.contains(where:ready.contains) }.flatMap { $0 })
    }

    var body: some View {
        List {
            Section {
                pane.frame(height:250)
                HStack {
                    Button("全选") { points = Set(paths.anchors.map(\.ref)) }
                        .keyboardShortcut("a",modifiers:.command)
                    Button("选中连通路径") { points = paths.expanding(points) }
                        .keyboardShortcut(.tab,modifiers:[])
                        .disabled(points.isEmpty)
                    Button("清空") { points = [] }
                }.buttonStyle(.borderless)
                Text("锚点 \(points.count) · 完整形状 \(complete.count) · 含液态组 \(selection.count)")
                    .font(.caption.monospacedDigit())
            } footer: {
                Text("显示源画稿。点蓝点单选锚点；点线或填色联选形状。完整选中一条形状的全部锚点才会计入排序，液态形状自动带上同组成员。")
            }
            Section("按编号选择锚点") {
                ForEach(paths.anchors, id:\.ref) { item in
                    let ref = item.ref
                    Button {
                        toggle([ref])
                    } label: {
                        HStack {
                            Image(systemName:points.contains(ref) ? "checkmark.circle.fill" : "circle")
                            Text("形状 \(ref.shape) · 节点 \(ref.command)")
                            Spacer()
                            if complete.contains(ref.shape) { Text("已联选").font(.caption) }
                        }
                    }
                    .accessibilityIdentifier("shapeStack.anchor.\(ref.shape).\(ref.command)")
                }
            }
        }
        .navigationTitle("路径联选")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.confirmationAction) {
                Button("采用") { chosen = selection; dismiss() }.disabled(!points.isEmpty && complete.isEmpty)
                    .accessibilityIdentifier("shapeStack.adopt")
            }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            for i in chosen where paths.groups.indices.contains(i) { points.formUnion(paths.groups[i]) }
            if points.isEmpty, let seed, let ref = paths.canonical(seed) { points.insert(ref) }
        }
    }

    private func toggle(_ group: [PointRef]) {
        if group.allSatisfy(points.contains) { points.subtract(group) }
        else { points.formUnion(group) }
    }

    private var pane: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let rect = VectorArt.computeBounds(art.shapes)
            let scale = min(max(1,Double(size.width)-24)/max(1,rect.width),
                            max(1,Double(size.height)-24)/max(1,rect.height))
            let project: (Vec2) -> CGPoint = { v in
                CGPoint(x:Double(size.width)/2+(v.x-rect.center.x)*scale,
                        y:Double(size.height)/2+(v.y-rect.center.y)*scale)
            }
            let shapes = art.shapes.map { projected($0.commands, project) }
            let ready = complete
            Canvas { context,_ in
                for (i, path) in shapes.enumerated() {
                    let paint = Color(hexString:art.shapes[i].fillHex)
                    context.fill(path, with:.color(paint.opacity(0.42)))
                    context.stroke(path,with:.color(ready.contains(i) ? Color.orange : Color.secondary),lineWidth:ready.contains(i) ? 3 : 1)
                }
                for item in paths.anchors {
                    let p = project(item.position)
                    let dot = Path(ellipseIn:CGRect(x:p.x-4,y:p.y-4,width:8,height:8))
                    context.fill(dot,with:.color(points.contains(item.ref) ? Color.orange : Color.blue))
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                var best: PointRef?, nearest = CGFloat(12)
                for item in paths.anchors.reversed() {
                    let p = project(item.position)
                    let distance = hypot(tap.location.x-p.x,tap.location.y-p.y)
                    if distance < nearest { nearest = distance; best = item.ref }
                }
                if let best { toggle([best]); return }
                for i in shapes.indices.reversed() {
                    let edge = shapes[i].strokedPath(StrokeStyle(lineWidth:14))
                    if edge.contains(tap.location) || shapes[i].contains(tap.location) {
                        toggle(paths.groups[i]); return
                    }
                }
            })
        }
    }

    private func projected(_ commands: [PathCommand], _ project: (Vec2) -> CGPoint) -> Path {
        var path = Path()
        for command in commands {
            switch command {
            case .move(let a): path.move(to:project(a))
            case .line(let a): path.addLine(to:project(a))
            case let .quad(c,to): path.addQuadCurve(to:project(to),control:project(c))
            case let .cubic(a,b,to): path.addCurve(to:project(to),control1:project(a),control2:project(b))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}
