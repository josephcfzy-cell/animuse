import SwiftUI

/// Edits one local draft. Reordering a subtraction is significant; do not
/// coalesce individual moves into project history until the user taps Save.
struct MaskStackMenu: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    @State private var editing = false
    var body: some View {
        Menu {
            if layer.jointPatch == nil {
                Button { vm.pause(); editing = true } label: {
                    Label("组合蒙版…", systemImage:"square.3.layers.3d")
                }.accessibilityIdentifier("mask.stack.open")
                if layer.maskLayerID != nil { Button("清除全部蒙版", role:.destructive) { vm.setMask(nil) } }
                if layer.kind != .particle {
                    Menu("替换为单层蒙版") {
                        ForEach(vm.project.sortedLayers.filter {
                            $0.isRenderable && $0.kind != .particle && $0.maskLayerID == nil &&
                            (layer.isolatedGroup != true || ($0.kind != .text && !$0.effectSettings.isActive)) &&
                            $0.id != layer.id && $0.jointPatch == nil && !(($0.kind == .image || $0.kind == .text) && $0.hasCurvers)
                        }) { m in Button(m.name) { vm.setMask(m.id) } }
                    }
                }
            }
        } label: {
            let count = layer.maskStencils.count
            Text(count > 1 ? "\(count) 层" : layer.maskLayerID.flatMap { vm.project.layer($0)?.name } ?? "无")
                .lineLimit(1)
        }
        .disabled(layer.jointPatch != nil)
        .accessibilityIdentifier("mask.stack.menu")
        .sheet(isPresented:$editing) { MaskStackEditor(layer:layer) }
    }
}

private struct MaskStackEditor: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layer: Layer
    @State private var epoch: UUID?
    @State private var entries: [MaskStencil] = []
    @State private var baseRevision: Int?
    @State private var registrations = [UUID:MaskStackEdit.PupilPlateRegistration]()
    @State private var offsets = [UUID:Vec2]()
    @State private var original: [MaskStencil] = []
    @State private var hide = false
    @State private var error = ""

    private var available: [Layer] {
        let used = Set(entries.map(\.source))
        let linked = Set(vm.project.linkedSceneList.flatMap { $0.layers.values })
        let project = vm.project
        let rawForParticle = layer.kind != .particle || entries.contains(where:{ $0.composited == true }) ||
            CompositeMaskGraph.hasSourceAncestor(of:layer,sources:CompositeMaskGraph.sources(in:project.layers),layer:{ project.layer($0) })
        return project.sortedLayers.filter { candidate in
            guard candidate.id != layer.id, !used.contains(candidate.id), !linked.contains(candidate.id),
                  candidate.jointPatch == nil else { return false }
            if CompositeMaskGraph.eligibleGroup(candidate) {
                return layer.kind != .particle || project.camera.multiplane?.enabled != true
            }
            guard rawForParticle, !candidate.effectSettings.isActive, candidate.maskLayerID == nil else { return false }
            return (candidate.kind == .vector && candidate.art?.isEmpty == false) ||
                   (candidate.kind == .image && !candidate.hasCurvers && candidate.boundBoneIDs.count <= 1)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("内容", value:layer.name)
                    Toggle("同时隐藏蒙版源", isOn:$hide).disabled(entries.isEmpty)
                } footer: {
                    if layer.kind == .particle {
                        Text("粒子先合成所有实例，再对整体应用蒙版和透明度。先选一个隔离组作为组合成来源；组内粒子可以保留自身的普通蒙版。")
                    } else if vm.project.camera.multiplane?.enabled == true {
                        if vm.project.camera.multiplane?.photoDefocus?.iris != nil {
                            Text("有限光圈下，隔离组与同栈的独立未绑定矢量可以外扩。平行镜头也可外扩符合尺寸的隐藏 RGBA PNG。先加组合成来源，再按顺序加减或相交。离屏输出按每眼与每条光线计算，画布是近似预览。")
                        } else {
                            Text("组合成蒙版可用清晰镜头或传统高斯景深，也可立体输出。组合成外扩需要有限光圈，不支持投影文字和粒子蒙版。")
                        }
                    } else {
                        Text("按从上到下的顺序合成。首项「添加」从全透明开始，首项「减去」或「相交」从完全显示开始。关闭源图层的眼睛仍可保留蒙版。")
                    }
                }
                ForEach(entries, id:\.source) { row in
                    if let i = entries.firstIndex(where: { $0.source == row.source }) {
                        section(row, index:i)
                    }
                }
                Section {
                    if entries.count < MaskStencil.limit {
                        let choices = available
                        Menu {
                            ForEach(Array(choices.enumerated()),id:\.element.id) { index, source in
                                let composite = CompositeMaskGraph.eligibleGroup(source)
                                let type = composite ? "组合成" : (source.kind == .image ? "PNG" : "矢量")
                                Button("\(index + 1). \(source.name) · \(type)") {
                                    entries.append(MaskStencil(source:source.id,composited:composite ? true : nil))
                                    error = ""
                                }
                                .accessibilityIdentifier("mask.stack.source." + source.id.uuidString)
                            }
                        } label: {
                            Label("添加蒙版源（\(entries.count)/\(MaskStencil.limit)）",systemImage:"plus.circle")
                        }
                        .accessibilityIdentifier("mask.stack.add")
                        .disabled(choices.isEmpty)
                        if choices.isEmpty { Text("没有可添加的本地矢量、未变形 PNG 或可合成的隔离组。").font(.footnote) }
                    }
                    if !entries.isEmpty {
                        Button("清空列表",role:.destructive) { entries.removeAll(); registrations.removeAll(); offsets.removeAll() }
                    }
                    if !error.isEmpty { Text(error).foregroundStyle(.red).font(.footnote) }
                } footer: { Text("反相作用于源图层的 Alpha，之后按强度合成。需要动态效果时，编辑源图层的透明度和位置关键帧。") }
            }
            .navigationTitle("组合蒙版")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") { save() }.disabled(epoch == nil || (entries == original && registrations.isEmpty && offsets.isEmpty && !hide))
                        .accessibilityIdentifier("mask.stack.save")
                }
            }
            .onAppear {
                if epoch == nil {
                    epoch = vm.documentEpoch; baseRevision = vm.revision
                    original = layer.maskStencils; entries = original
                }
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }

    // Consult the unsaved draft. Adding the first isolated source can
    // enable ink expansion in the same edit. Never block switching OFF.
    private func mayExpand(_ row:MaskStencil) -> Bool {
        let project = vm.project
        guard project.camera.multiplane?.enabled == true,
              entries.contains(where:{ $0.composited == true }) ||
                !CompositeMaskGraph.sources(in:project.layers).isEmpty else { return true }
        guard project.camera.multiplane?.photoDefocus?.iris != nil else { return false }
        if row.composited == true { return true }
        guard entries.contains(where:{ $0.composited == true }),
              let source = project.layer(row.source) else { return false }
        return source.parentID == nil && (CompositeMaskGraph.isFreeProjectedVector(source) ||
            CompositeMaskGraph.isPupilAlphaPNG(source,in:project))
    }

    private func section(_ row: MaskStencil, index i: Int) -> some View {
        Section {
            Picker("运算",selection:binding(row,\.operation)) {
                ForEach(MaskStencil.Operation.allCases,id:\.self) { op in Text(op.label).tag(op) }
            }.pickerStyle(.segmented)
            Toggle("反相",isOn:binding(row,\.inverted))
            let expand = binding(row,\.expandPixel)
            Toggle("向外扩一像素",isOn:Binding(get:{ expand.wrappedValue == true },
                                                 set:{ on in
                                                     expand.wrappedValue = on ? true : nil
                                                     if !on { registrations[row.source] = nil; offsets[row.source] = nil }
                                                 }))
                .disabled(expand.wrappedValue != true && !mayExpand(row))
                .accessibilityIdentifier("mask.stack.expandPixel." + row.source.uuidString)
            if row.composited == true {
                Text("取整组实际合成 Alpha，计入组透明度、子层眼睛、蒙版和子层效果；关闭源组眼睛仅隐藏原画。")
                    .font(.footnote)
            } else if vm.project.layer(row.source)?.kind == .vector {
                let fill = binding(row,\.excludeStrokes)
                Toggle("排除描边",isOn:Binding(get:{ fill.wrappedValue == true },
                                              set:{ fill.wrappedValue = $0 ? true : nil }))
                    .accessibilityIdentifier("mask.stack.fillOnly." + row.source.uuidString)
                if row.excludeStrokes == true {
                    Text("仅采样填充，不会删除原画描边。无填充的线稿将得到透明蒙版。").font(.footnote)
                }
            }
            if row.expandPixel == true, let initial = MaskStackEdit.pupilPlateRegistration(target:layer.id,
                    source:row.source,in:vm.project) {
                let setting = registrations[row.source] ?? initial
                plateRotation(row.source,initial:initial)
                Toggle("胶片水平镜像",isOn:Binding(get:{ setting.mirrored },set:{ mirror in
                    requestRegistration(row.source,degrees:setting.degrees,mirrored:mirror,mirroredY:setting.mirroredY,initial:initial)
                })).accessibilityIdentifier("mask.stack.plateMirror." + row.source.uuidString)
                Toggle("胶片垂直镜像",isOn:Binding(get:{ setting.mirroredY },set:{ mirror in
                    requestRegistration(row.source,degrees:setting.degrees,mirrored:setting.mirrored,
                        mirroredY:mirror,initial:initial)
                })).accessibilityIdentifier("mask.stack.plateMirrorY." + row.source.uuidString)
                let delta = offsets[row.source] ?? .zero
                Stepper("向右偏移：\(delta.x.formatted()) px",value:offsetBinding(row.source,xAxis:true),
                        in:MaskStackEdit.pupilPlateOffsetRange,step:MaskStackEdit.pupilPlateOffsetStep)
                    .accessibilityIdentifier("mask.stack.plateOffsetX." + row.source.uuidString)
                Stepper("向下偏移：\(delta.y.formatted()) px",value:offsetBinding(row.source,xAxis:false),
                        in:MaskStackEdit.pupilPlateOffsetRange,step:MaskStackEdit.pupilPlateOffsetStep)
                    .accessibilityIdentifier("mask.stack.plateOffsetY." + row.source.uuidString)
            }
            HStack {
                Text("强度")
                Slider(value:binding(row,\.opacity),in:0...1,step:0.01)
                Text(row.opacity,format:.percent.precision(.fractionLength(0))).monospacedDigit()
            }
            HStack {
                Button("上移") { move(row.source, by:-1) }.disabled(i == 0)
                Button("下移") { move(row.source, by:1) }.disabled(i == entries.count-1)
                Spacer()
                Button("移除",role:.destructive) {
                    entries.removeAll { $0.source == row.source }
                    registrations[row.source] = nil
                    offsets[row.source] = nil
                }
            }.buttonStyle(.borderless)
        } header: {
            Text("\(i+1). \(vm.project.layer(row.source)?.name ?? "素材缺失")" + (row.composited == true ? " · 组合成" : ""))
        }
    }

    private func plateRotation(_ id:UUID,initial:MaskStackEdit.PupilPlateRegistration) -> some View {
        let angles = MaskStackEdit.PupilPlateRegistration.rotations
        let degrees = Binding<Int>(get:{ (registrations[id] ?? initial).degrees },set:{ angle in
            let current = registrations[id] ?? initial
            requestRegistration(id,degrees:angle,mirrored:current.mirrored,mirroredY:current.mirroredY,initial:initial)
        })
        return VStack {
            Stepper("胶片旋转：\(degrees.wrappedValue)°",value:degrees,in:angles)
                .accessibilityIdentifier("mask.stack.plateRotation." + id.uuidString)
            Slider(value:Binding<Double>(get:{ Double(degrees.wrappedValue) },
                                         set:{ degrees.wrappedValue = Int($0.rounded()) }),
                   in:Double(angles.lowerBound)...Double(angles.upperBound),step:1)
                .accessibilityLabel("胶片旋转")
                .accessibilityValue("\(degrees.wrappedValue) 度")
                .accessibilityIdentifier("mask.stack.plateRotationSlider." + id.uuidString)
        }
    }

    private func requestRegistration(_ id:UUID,degrees:Int,mirrored:Bool,mirroredY:Bool,
                                     initial:MaskStackEdit.PupilPlateRegistration) {
        guard let value = MaskStackEdit.PupilPlateRegistration(degrees:degrees,mirrored:mirrored,
                                                               mirroredY:mirroredY) else { return }
        registrations[id] = value == initial ? nil : value
        error = ""
    }

    private func offsetBinding(_ id:UUID,xAxis:Bool) -> Binding<Double> {
        Binding(get:{
            let delta = offsets[id] ?? .zero
            return xAxis ? delta.x : delta.y
        },set:{ value in
            let before = offsets[id] ?? .zero
            let after = xAxis ? Vec2(value,before.y) : Vec2(before.x,value)
            offsets[id] = after == .zero ? nil : after
            error = ""
        })
    }

    private func binding<T>(_ row: MaskStencil, _ key: WritableKeyPath<MaskStencil,T>) -> Binding<T> {
        Binding(get: { (entries.first { $0.source == row.source } ?? row)[keyPath:key] }, set: { value in
            if let i = entries.firstIndex(where: { $0.source == row.source }) { entries[i][keyPath:key] = value }
        })
    }
    private func move(_ id: UUID, by delta:Int) {
        if let i = entries.firstIndex(where: { $0.source == id }), entries.indices.contains(i+delta) { entries.swapAt(i,i+delta) }
    }
    private func save() {
        guard vm.documentEpoch == epoch, vm.project.layer(layer.id)?.maskStencils == original,
              (registrations.isEmpty && offsets.isEmpty) || vm.revision == baseRevision else {
            error = "图层已经更改，请取消后重新打开。"; return
        }
        var next = vm.project
        do {
            let edit: MaskStackEdit.Edit = entries.isEmpty ? .clear(target:layer.id) : .set(target:layer.id,entries:entries)
            try MaskStackEdit.apply(edit,in:&next)
            if hide {
                let ids = Set(entries.map(\.source))
                for i in next.layers.indices where ids.contains(next.layers[i].id) { next.layers[i].visible = false }
            }
            for (source,setting) in registrations {
                try MaskStackEdit.registerPupilPlate(target:layer.id,source:source,setting,in:&next)
            }
            for (source,delta) in offsets {
                try MaskStackEdit.offsetPupilPlate(target:layer.id,source:source,delta,in:&next)
            }
            vm.mutate(label:"组合蒙版",coalesce:0) { $0 = next }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
