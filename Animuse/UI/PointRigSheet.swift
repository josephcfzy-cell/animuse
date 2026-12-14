import SwiftUI

struct PointRigButton: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    @State private var source: PointRigSheet.Source?

    var body: some View {
        Button {
            vm.pause()
            let focused = vm.selection.layerID == layer.id ? vm.selectedPoint : nil
            source = .init(layer:layer, epoch:vm.documentEpoch, revision:vm.revision, point:focused)
        } label: {
            Label("逐点绑定／柔性骨组…",systemImage:"point.3.connected.trianglepath.dotted")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("pointRig.open")
        .sheet(item:$source) { item in PointRigSheet(source:item).environmentObject(vm) }
    }
}

/// The tap plane uses rest anchors for stable picking, including on layers
/// which have point animation. The proof pane compares the current posed
/// geometry before and after the exact same Core transaction used by chat.
struct PointRigSheet: View {
    struct Source: Identifiable {
        var id: UUID { layer.id }
        let layer: Layer
        let epoch: UUID
        let revision: Int
        let point: PointRef?
    }
    private enum Mode: String, CaseIterable {
        case pin = "固定", free = "释放", flexi = "柔性", palette = "骨组"
    }
    private struct Preview {
        let edit: PointRigEdit.Edit
        let before, after: VectorShape
    }
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let source: Source
    @State private var mode = Mode.pin
    @State private var shape = 0
    @State private var selected = Set<Int>()
    @State private var bone: UUID?
    @State private var subset = [UUID]()
    @State private var preview: Preview?
    @State private var message = ""
    @State private var confirmClear = false
    @State private var seeded = false

    private var stale: Bool { source.epoch != vm.documentEpoch || source.revision != vm.revision }
    private var shapes: [VectorShape] { source.layer.art?.shapes ?? [] }
    private var bones: [Bone] { vm.project.orderedBones.filter { PointRigEdit.available($0,in:vm.project) } }
    private var anchors: [Int] {
        guard shapes.indices.contains(shape) else { return [] }
        let commands = shapes[shape].commands
        return commands.indices.filter { commands[$0].endPoint != nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                if stale {
                    Text("工程已更改，请关闭后重新选择。")
                } else if !PointRigEdit.canEdit(source.layer,in:vm.project) {
                    Text(PointRigEdit.Failure.layer.localizedDescription)
                } else if bones.isEmpty {
                    Text("请先在骨骼面板创建可用的本机骨骼。")
                } else if shapes.indices.contains(shape) {
                    sourceSection
                    controlSection
                    proofSection
                }
            }
            .navigationTitle("逐点骨骼绑定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onAppear {
                guard !seeded else { return }
                seeded = true
                subset = PointRigEdit.flexibleIDs(source.layer)
                if let point = source.point, point.role == .anchor,
                   shapes.indices.contains(point.shape),
                   shapes[point.shape].commands.indices.contains(point.command),
                   shapes[point.shape].commands[point.command].endPoint != nil {
                    shape = point.shape
                    selected = [point.command]
                }
            }
            .onChange(of:vm.currentTime) { _,_ in invalidate() }
            .confirmationDialog("解除整层逐点和柔性绑定？所有节点将恢复图层空间，保留原稿和动画键。",isPresented:$confirmClear,titleVisibility:.visible) {
                Button("解除整层绑定",role:.destructive) { commit(.detach) }
                Button("取消",role:.cancel) {}
            }
        }
    }

    private var sourceSection: some View {
        Section {
            Picker("原始形状",selection:Binding(get:{ shape },set:{ next in
                shape = next; selected = []; invalidate()
            })) {
                ForEach(shapes.indices,id:\.self) { i in Text("形状 \(i)").tag(i) }
            }.accessibilityIdentifier("pointRig.shape")
            if mode != .palette {
                plane(shapes[shape],after:nil)
                NavigationLink("按编号选择 · 已选 \(selected.count)") { anchorList }
                    .accessibilityIdentifier("pointRig.anchors")
                HStack {
                    Button("全部选择") { selected = Set(anchors); invalidate() }
                        .disabled(anchors.count > 128)
                    Spacer()
                    Button("取消选择") { selected.removeAll(); invalidate() }
                }.buttonStyle(.borderless)
            }
        } header: { Text(source.layer.name) }
          footer: { Text("以基准稿选点，形状和节点编号从 0 开始，与 AI 指令一致。轻点多选，闭合接缝与相应控制柄自动跟随。") }
    }

    private var anchorList: some View {
        List(anchors,id:\.self) { i in
            Button { toggle(i) } label: {
                HStack {
                    Text("节点 \(i)").monospacedDigit()
                    Text(describe(i)).foregroundStyle(.secondary)
                    Spacer()
                    if selected.contains(i) { Image(systemName:"checkmark") }
                }
            }.accessibilityIdentifier("pointRig.anchor.\(i)")
        }.navigationTitle("原始锚点")
    }

    private var controlSection: some View {
        Section {
            Picker("编辑",selection:$mode) {
                ForEach(Mode.allCases,id:\.self) { m in Text(m.rawValue).tag(m) }
            }.pickerStyle(.segmented).onChange(of:mode) { _,_ in invalidate() }
            if mode == .pin {
                Picker("固定到骨骼",selection:$bone) {
                    Text("请选择").tag(nil as UUID?)
                    ForEach(bones) { b in Text(boneLabel(b)).tag(Optional(b.id)) }
                }.onChange(of:bone) { _,_ in invalidate() }.accessibilityIdentifier("pointRig.pin")
            } else if mode == .palette {
                Text("按点选顺序设置全层柔性范围，保留固定和已释放的节点。与独立固定骨合计最多 60 根。")
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(bones) { b in
                    Button {
                        if let k = subset.firstIndex(of:b.id) { subset.remove(at:k) }
                        else if subset.count < 60 { subset.append(b.id) }
                        invalidate()
                    } label: {
                        HStack {
                            Text(boneLabel(b))
                            Spacer()
                            if let n = subset.firstIndex(of:b.id) {
                                Text("\(n+1)").monospacedDigit()
                                Image(systemName:"checkmark.circle.fill")
                            } else { Image(systemName:"circle") }
                        }
                    }.accessibilityIdentifier("pointRig.bone.\(b.id.uuidString)")
                }
            } else if mode == .free {
                Text("仅选中的点恢复图层空间，保留原有节点帧。")
            } else {
                Text("所选点由下列骨组共同驱动；要改骨骼范围，请选「骨组」。")
            }
        } footer: {
            let labels = PointRigEdit.flexibleIDs(source.layer).compactMap { vm.project.bone($0)?.name }
            Text("当前柔性骨组：" + (labels.isEmpty ? "未设置" : labels.joined(separator:"、")))
        }
    }

    private var proofSection: some View {
        Section {
            Button("预览当前帧 · " + vm.frameLabel) { prepare() }
                .accessibilityIdentifier("pointRig.preview")
            if let preview {
                plane(preview.before,after:preview.after)
                Text("蓝色为当前轮廓，绿色为编辑后。若此帧骨骼未偏离基准姿势，两者会重合。修改对全片生效。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("应用到工程") { commit(preview.edit) }
                    .accessibilityIdentifier("pointRig.apply")
            }
            if !message.isEmpty { Text(message).foregroundStyle(.orange) }
            if !source.layer.boundBoneIDs.isEmpty {
                Button("解除整层绑定…",role:.destructive) { confirmClear = true }
                    .accessibilityIdentifier("pointRig.detach")
            }
        }
    }

    private func boneLabel(_ b: Bone) -> String {
        let n = vm.project.boneIndex(b.id).map { String($0+1) } ?? "?"
        return n + " · " + b.name
    }

    private func describe(_ k: Int) -> String {
        switch PointRigEdit.binding(source.layer,shape:shape,anchor:k) {
        case .free: return "未绑定"
        case .flexi: return "柔性"
        case .pin(let id): return vm.project.bone(id).map { "固定：" + boneLabel($0) } ?? "骨骼缺失"
        case nil: return "不可用"
        }
    }

    private func invalidate() { preview = nil; message = "" }
    private func toggle(_ i: Int) {
        invalidate()
        if selected.contains(i) { selected.remove(i) }
        else if selected.count < 128 { selected.insert(i) }
        else { message = PointRigEdit.Failure.selection.localizedDescription }
    }

    private func prepare() {
        invalidate()
        do {
            guard !stale else { throw PointRigEdit.Failure.stale }
            let edit: PointRigEdit.Edit
            if mode == .palette { edit = .palette(subset) }
            else {
                let binding: PointRigEdit.Binding
                if mode == .pin {
                    guard let bone else { throw PointRigEdit.Failure.bone }
                    binding = .pin(bone)
                } else { binding = mode == .free ? .free : .flexi }
                edit = .points(shape:shape,anchors:selected.sorted(),binding:binding)
            }
            var next = vm.project
            try PointRigEdit.apply(edit,layer:source.id,in:&next)
            func posed(_ p: Project) throws -> VectorShape {
                let pose = Pose(project:p,time:vm.currentTime)
                guard let layer = pose.layerAt(source.id), let value = VectorPointPose(layer:layer,pose:pose),
                      value.posed.shapes.indices.contains(shape) else { throw PointRigEdit.Failure.layer }
                return value.posed.shapes[shape]
            }
            preview = try Preview(edit:edit,before:posed(vm.project),after:posed(next))
        } catch { message = error.localizedDescription }
    }

    private func commit(_ edit: PointRigEdit.Edit) {
        do {
            try vm.editPointRig(edit,layer:source.id,epoch:source.epoch,revision:source.revision)
            dismiss()
        } catch { message = error.localizedDescription }
    }

    private func plane(_ before: VectorShape, after: VectorShape?) -> some View {
        let extent = VectorArt.computeBounds([before] + (after.map { [$0] } ?? []))
        return GeometryReader { proxy in
            let k = min(max(1,Double(proxy.size.width)-28)/max(1,extent.width),
                        max(1,Double(proxy.size.height)-28)/max(1,extent.height))
            let project: (Vec2) -> CGPoint = { v in
                CGPoint(x:proxy.size.width/2 + CGFloat((v.x-extent.center.x)*k),
                        y:proxy.size.height/2 + CGFloat((v.y-extent.center.y)*k))
            }
            Canvas { context,_ in
                func path(_ s:VectorShape) -> Path {
                    Path { line in
                        for c in s.commands {
                            switch c {
                            case .move(let a): line.move(to:project(a))
                            case .line(let a): line.addLine(to:project(a))
                            case .quad(let c,let a): line.addQuadCurve(to:project(a),control:project(c))
                            case .cubic(let a,let b,let v): line.addCurve(to:project(v),control1:project(a),control2:project(b))
                            case .close: line.closeSubpath()
                            }
                        }
                    }
                }
                context.stroke(path(before),with:.color(Theme.blue),lineWidth:1.75)
                if let after { context.stroke(path(after),with:.color(Theme.green),lineWidth:2) }
                else {
                    for (i,cmd) in before.commands.enumerated() {
                        guard let v = cmd.endPoint else { continue }
                        let point = project(v)
                        let box = CGRect(x:point.x-4,y:point.y-4,width:8,height:8)
                        context.fill(Path(ellipseIn:box),with:.color(selected.contains(i) ? Theme.accent : Theme.blue))
                    }
                }
            }
            .background(Theme.card,in:RoundedRectangle(cornerRadius:12))
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { event in
                guard after == nil else { return }
                var best: Int?, distance = CGFloat(18)
                for (i,c) in before.commands.enumerated() {
                    guard let v = c.endPoint else { continue }
                    let point = project(v)
                    let d = hypot(point.x-event.location.x,point.y-event.location.y)
                    if d < distance { best = i; distance = d }
                }
                if let best { toggle(best) }
            })
        }
        .frame(height:190)
        .accessibilityLabel(after == nil ? "基准矢量，可在按编号选择中指定锚点" : "当前帧修改前后轮廓")
    }
}
