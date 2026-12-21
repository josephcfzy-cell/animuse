import SwiftUI

struct BonesPanel: View {
    @EnvironmentObject var vm: AppModel
    @State private var renameText = ""
    @State private var renameTarget: UUID?
    @State private var showRigSets = false
    @State private var showChainIK = false
    @State private var showSpaces = false
    @State private var showDial = false
    @State private var showLocalChain = false
    @State private var showPoseReflect=false
    @State private var showClothStage = false
    @State private var showRigidStage = false
    @State private var showSpringFollow = false
    @State private var showHiddenControls = false
    @State private var labelTarget: Bone?
    @State private var pinToEdit: Bone?
    @State private var followBone: Bone?

    var body: some View {
        let inactive = RigActivation(vm.project, at: vm.currentTime).inactive
        let selected = vm.selectedBone.flatMap { inactive.contains($0.id) ? nil : $0 }
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label2(text: "骨骼 · 点选后在画布上拖动")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { vm.addBone(childOf: selected?.id) } label: {
                    Label(selected == nil ? "根骨骼" : "子骨骼", systemImage: "plus").font(.caption)
                }
                .buttonStyle(.bordered)
                if vm.dynamicsBoneCount > 0 {
                    Button { vm.bakePhysics() } label: { Label(vm.baking ? "烘焙中…" : "烘焙物理 (\(vm.dynamicsBoneCount))", systemImage: "wind") }.font(.caption)
                        .disabled(vm.baking)
                        .buttonStyle(.bordered).tint(Theme.green)
                }
                if selected != nil {
                    Button(role: .destructive) { vm.deleteSelected() } label: { Image(systemName: "trash") }
                        .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            List {
                Button { vm.pause(); showRigidStage = true } label: {
                    Label("刚体碰撞 · 图层烘焙",systemImage:"circle.grid.cross")
                }
                .accessibilityIdentifier("rigidStage.open")
                Button { vm.pause(); showClothStage = true } label: {
                    Label("布面与撕裂 · 节点烘焙",systemImage:"square.grid.3x3")
                }
                .accessibilityIdentifier("clothStage.open")
                Button { vm.pause(); showSpringFollow = true } label: {
                    Label("骨骼错帧与弹性 · 五通道烘焙",systemImage:"waveform.path")
                }
                .accessibilityIdentifier("springFollow.open")
                Button {
                    vm.pause();showPoseReflect=true
                } label: {
                    Label("按配对镜像姿势…",systemImage:"figure.arms.open")
                }.accessibilityIdentifier("poseReflect.open")
                Button { vm.pause(); showDial = true } label: {
                    Label("智能骨骼 · 双向修形与属性", systemImage: "dial.medium")
                }
                .disabled(vm.project.bones.isEmpty && vm.project.actionList.isEmpty)
                .accessibilityIdentifier("smartDial.open")
                Button {
                    vm.pause(); showLocalChain = true
                } label: {
                    Label("描点建立骨链…", systemImage:"point.topleft.down.to.point.bottomright.curvepath")
                }
                .accessibilityIdentifier("localRig.chain.open")
                Button {
                    vm.pause()
                    showRigSets = true
                } label: {
                    HStack {
                        Label("多角度骨架", systemImage: "square.stack.3d.up")
                        Spacer()
                        Text("\(vm.project.rigSetList.count) 组").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }
                .accessibilityIdentifier("rigSets.open")
                Button {
                    vm.pause()
                    showChainIK = true
                } label: {
                    HStack {
                        Label("多段 IK · 目标与混合", systemImage: "point.3.connected.trianglepath.dotted")
                        Spacer()
                        Text("\(vm.project.bones.filter { $0.ikChain != nil }.count) 条").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }
                .accessibilityIdentifier("chainIK.open")
                Button {
                    vm.pause()
                    showSpaces = true
                } label: {
                    HStack {
                        Label("父级动画 · 跳过 IK", systemImage: "arrow.triangle.branch")
                        Spacer()
                        Text("\(vm.project.bones.reduce(0) { $0 + ($1.parentCuts?.count ?? 0) }) 键").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }
                .accessibilityIdentifier("boneSpace.open")
                Toggle("列表显示隐藏控制骨",isOn:$showHiddenControls)
                    .accessibilityIdentifier("boneVisibility.showHidden")
                ForEach(vm.project.parented(at: vm.currentTime).orderedBones.filter {
                    !inactive.contains($0.id) && !$0.tags.contains("local-rig:anchor") &&
                    (showHiddenControls || !$0.tags.contains(RigVisibility.tag))
                }) { bone in
                    row(bone)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            if let b = selected {
                controls(b)
            }
            let drivers = vm.project.smartBoneList.filter { !inactive.contains($0.boneID) }
            if !drivers.isEmpty {
                Divider2()
                HStack(spacing: 8) {
                    Label2(text: "智能骨骼")
                    ForEach(drivers) { sb in
                        Chip(text: sb.name) {}
                            .contextMenu { Button("删除", role: .destructive) { vm.deleteSmartBone(sb.id) } }
                    }
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
        .sheet(isPresented:$showRigidStage) { RigidStageSheet().environmentObject(vm) }
        .sheet(isPresented:$showClothStage) { ClothStageSheet().environmentObject(vm) }
        .sheet(isPresented:$showSpringFollow) { SpringFollowSheet().environmentObject(vm) }
        .sheet(isPresented: $showDial) { SmartDialSheet().environmentObject(vm) }
        .sheet(isPresented: $showSpaces) { BoneSpacesSheet().environmentObject(vm) }
        .sheet(isPresented: $showChainIK) { ChainIKSheet().environmentObject(vm) }
        .sheet(item:$labelTarget) { bone in
            RigControlLabelForm(bone:bone).environmentObject(vm)
        }
        .sheet(item:$followBone) { bone in
            FKFollowSheet(boneID:bone.id).environmentObject(vm)
        }
        .sheet(item:$pinToEdit) { bone in
            PinRadiusSheet(boneID:bone.id).environmentObject(vm)
        }
        .sheet(isPresented: $showLocalChain) {
            LocalRigSheet(layerID:nil).environmentObject(vm)
        }
        .sheet(isPresented:$showPoseReflect) {PoseReflectSheet().environmentObject(vm)}
        .sheet(isPresented: $showRigSets) { RigSetsSheet().environmentObject(vm) }
        .alert("重命名骨骼", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("名称", text: $renameText)
            Button("确定") {
                if let id = renameTarget, let i = vm.project.boneIndex(id) {
                    let n = renameText.trimmingCharacters(in: .whitespaces)
                    if !n.isEmpty { vm.mutate { $0.bones[i].name = n } }
                }
                renameTarget = nil
            }
            Button("取消", role: .cancel) { renameTarget = nil }
        }
    }

    private func depth(_ b: Bone) -> Int {
        var d = 0
        var cur = b
        var seen = Set<UUID>()
        while let p = cur.activeParentID(at: vm.currentTime).flatMap({ vm.project.bone($0) }), !seen.contains(p.id) {
            seen.insert(p.id); d += 1; cur = p
        }
        return d
    }

    private func row(_ bone: Bone) -> some View {
        let selected = vm.selection.boneID == bone.id
        let hasKeys = bone.parentCuts != nil || !bone.anim.isEmpty || (bone.ikChain.map { !$0.influence.isEmpty || !$0.cuts.isEmpty } ?? false)
        return HStack(spacing: 8) {
            Text("").frame(width: CGFloat(depth(bone)) * 16, height: 1)
            if depth(bone) > 0 {
                Image(systemName: "arrow.turn.down.right").font(.caption2).foregroundStyle(Theme.secondary)
            }
            Circle().fill(Theme.bone(bone.colorHex)).frame(width: 12, height: 12)
                .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
            VStack(alignment: .leading, spacing: 1) {
                Text(bone.name).font(.subheadline)
                    .foregroundStyle(bone.tags.contains(RigVisibility.tag) ? Theme.secondary : Theme.text).lineLimit(1)
                if let title = bone.controlLabel { Text(title).font(.caption2).foregroundStyle(Theme.bone(bone.colorHex)).lineLimit(1) }
                if bone.tags.contains(RigVisibility.tag) {
                    Label("画布已隐藏",systemImage:"eye.slash").font(.caption2).foregroundStyle(Theme.secondary)
                }
                if !bone.tags.isEmpty {
                    Text(bone.tags.joined(separator: " · ")).font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer()
            if let group = vm.project.rigSetList.first(where: { $0.rootIDs.contains(bone.id) }) {
                Menu {
                    ForEach(group.rootIDs, id: \.self) { id in
                        Button {
                            do { try vm.applyRigEdit(.set(group: group.id, root: id)) }
                            catch { vm.showToast(error.localizedDescription, error: true) }
                        } label: {
                            Label(vm.project.bone(id)?.name ?? "角度", systemImage: id == bone.id ? "checkmark" : "key")
                        }
                    }
                } label: {
                    Image(systemName: "square.stack.3d.up").frame(minWidth: 36, minHeight: 32)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("在当前帧切换" + group.name)
                .accessibilityIdentifier("rigSets.quick." + group.name)
            }
            if hasKeys {
                Image(systemName: "key.fill").font(.caption2).foregroundStyle(Theme.accent)
            }
            if bone.ikLocked == true {
                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.secondary)
                    .accessibilityLabel("跳过 IK")
            }
            if bone.bendSign < 0 {
                Image(systemName: "arrow.turn.up.left").font(.caption2).foregroundStyle(Theme.blue)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 3)
        .background(selected ? Theme.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(bone.name)
        .accessibilityIdentifier("bone." + bone.name)
        .onTapGesture { vm.selectBone(bone.id) }
        .contextMenu {
            Button("控制骨标牌与颜色…") { vm.pause(); labelTarget = bone }.accessibilityIdentifier("boneLabel.open")
            let hidden = bone.tags.contains(RigVisibility.tag)
            Button(hidden ? "在画布显示控制骨" : "在画布隐藏控制骨") {
                do { try vm.setRigVisibility(bones:[bone.id],hidden:!hidden) }
                catch { vm.showToast(error.localizedDescription,error:true) }
            }.accessibilityIdentifier("boneVisibility.toggle")
            Button(hidden ? "显示整个骨骼分支" : "隐藏整个骨骼分支") {
                do { try vm.setRigVisibility(bones: RigVisibility.branch(bone.id,in:vm.project),hidden:!hidden) }
                catch { vm.showToast(error.localizedDescription,error:true) }
            }
            if bone.tags.contains("local-rig:pin") { Button("调整针骨半径…") { pinToEdit = bone } }
            if !bone.isIKTarget && !bone.tags.contains("local-rig:pin") {
                Button("实时错帧跟随…") { vm.pause(); followBone = bone }
                    .accessibilityIdentifier("fkFollow.open")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { vm.selectBone(bone.id); vm.deleteSelected() } label: { Label("删除", systemImage: "trash") }
            Button { renameText = bone.name; renameTarget = bone.id } label: { Label("重命名", systemImage: "pencil") }.tint(Theme.blue)
        }
    }

    private func controls(_ b: Bone) -> some View {
        VStack(spacing: 8) {
            Divider2()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Label2(text: "IK 弯曲方向")
                    Picker("", selection: Binding(get: { b.bendSign }, set: { vm.setBendSign($0) })) {
                        Text("正向").tag(1.0)
                        Text("反向").tag(-1.0)
                    }
                    .pickerStyle(.segmented).frame(width: 150)
                    Spacer()
                    Button("重置姿势") { vm.resetBonePose(b.id) }.font(.caption).buttonStyle(.bordered)
                    if b.parentID != nil {
                        if b.ikTargetID == nil {
                            Button { vm.makeIKTarget(for: b) } label: { Label("加 IK 手柄", systemImage: "scope") }.font(.caption).buttonStyle(.bordered).tint(Theme.purple)
                        } else {
                            Button { vm.clearIKTarget(for: b) } label: { Label(b.ikChain == nil ? "移除 IK 手柄" : "解除多段 IK", systemImage: "scope") }.font(.caption).buttonStyle(.bordered)
                            if let id = b.ikHandle(at:vm.currentTime) {
                                Button { vm.selection = .bone(id) } label: {
                                    Label("选中手柄",systemImage:"hand.point.up.left")
                                }.font(.caption).buttonStyle(.bordered)
                            }
                        }
                    }
                    Button { vm.addBone(childOf: b.id) } label: { Label("加子骨骼", systemImage: "plus") }.font(.caption).buttonStyle(.bordered)
                }
                .padding(.horizontal, 12)
            }
            HStack(spacing: 10) {
                Toggle(isOn: Binding(get: { b.dynamics != nil }, set: { _ in vm.toggleDynamics(b) })) {
                    Label("弹簧动力学", systemImage: "waveform.path.ecg").font(.caption)
                }
                .toggleStyle(.button).tint(b.dynamics != nil ? Theme.green : Theme.secondary)
                if let d = b.dynamics {
                    Label2(text: "刚度")
                    Slider(value: Binding(get: { d.stiffness }, set: { vm.setStiffness(b, $0) }), in: 20...400)
                    Text(String(format: "%.0f", d.stiffness)).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                }
            }
            if let d = b.dynamics {
                HStack(spacing: 10) {
                    Label2(text: "风")
                    Slider(value: Binding(get: { d.wind }, set: { v in vm.setWind(b, v) }), in: 0...12)
                    Text(String(format: "%.1f", d.wind)).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                    Toggle("地面", isOn: Binding(get: { d.floorY != nil }, set: { on in vm.setFloor(b, on ? (d.floorY ?? vm.project.canvasHeight * 0.9) : nil) }))
                        .toggleStyle(.button).tint(d.floorY != nil ? Theme.green : Theme.secondary)
                    Toggle("互碰", isOn: Binding(get: { d.collide }, set: { on in vm.setCollide(b, on) }))
                        .toggleStyle(.button).tint(d.collide ? Theme.red : Theme.secondary)
                    if b.tags.contains("cloth") {
                        Toggle("撕裂", isOn: Binding(get: { d.tearDistance > 0 }, set: { on in vm.setTear(b, on ? 8 : 0) }))
                            .toggleStyle(.button).tint(d.torn ? Theme.red : (d.tearDistance > 0 ? Theme.accent : Theme.secondary))
                        if d.torn { Label2(text: "此链接已撕裂") }
                    }
                    if d.floorY != nil {
                        Slider(value: Binding(get: { d.floorY ?? 0 }, set: { v in vm.setFloor(b, v) }), in: 0...vm.project.canvasHeight)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 6)
            }
        }
        .padding(.vertical, 8)
    }
}

/// Shows the evaluated rig, not just the bind hierarchy, while scrubbing.
private struct BoneSpacesSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: UUID?
    @State private var destination: UUID?
    @State private var secondBone: UUID?
    @State private var secondParent: UUID?
    @State private var problem: String?

    private var bones: [Bone] { vm.project.orderedBones.filter { !$0.isIKTarget } }
    private var current: Bone? { vm.project.bone(selected) }
    private func name(_ id: UUID?) -> String { vm.project.bone(id)?.name ?? "世界坐标" }
    private func refresh() { destination = current?.activeParentID(at: vm.currentTime) }

    var body: some View {
        NavigationStack {
            Form {
                if bones.isEmpty {
                    Text("请先创建一根骨骼。")
                } else {
                    Picker("骨骼", selection: $selected) {
                        ForEach(bones) { b in Text(b.name).tag(Optional(b.id)) }
                    }
                    .accessibilityIdentifier("boneSpace.bone")
                    if let bone = current {
                        playhead(bone, vm.pose)
                        controls(bone)
                        simultaneous(bone)
                        keys(bone)
                    }
                }
            }
            .navigationTitle("父级动画 · 跳过 IK")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { vm.undo(); refresh() } label: { Image(systemName: "arrow.uturn.backward") }
                        .disabled(!vm.history.canUndo).accessibilityLabel("撤销").accessibilityIdentifier("boneSpace.undo")
                    Button { vm.redo(); refresh() } label: { Image(systemName: "arrow.uturn.forward") }
                        .disabled(!vm.history.canRedo).accessibilityLabel("重做").accessibilityIdentifier("boneSpace.redo")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        if let b = current { vm.selectBone(b.id) }
                        dismiss()
                    }
                }
            }
            .onAppear {
                selected = bones.first { $0.id == vm.selectedBone?.id }?.id ?? bones.first?.id
                refresh()
            }
            .onChange(of: selected) { _, _ in refresh() }
            .onChange(of: vm.currentTime) { _, _ in refresh() }
            .alert("未保存", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("知道了") { problem = nil }
            } message: { Text(problem ?? "") }
        }
    }

    private func run(_ edit: ChainEdit) {
        do { try vm.applyChainEdit(edit); refresh() }
        catch { problem = error.localizedDescription }
    }

    private func playhead(_ b: Bone, _ pose: Pose) -> some View {
        Section {
            if pose.inactiveBoneIDs.contains(b.id) {
                Text("此角度未激活，请切到该骨骼可见的帧。")
            } else {
                BoneSpacePreview(pose: pose, focus: b).frame(height: 134)
                LabeledContent("当前父级", value: name(b.activeParentID(at: vm.currentTime)))
            }
            HStack {
                Button { vm.stepFrames(-1) } label: { Image(systemName: "backward.frame") }
                    .accessibilityLabel("上一帧")
                Spacer()
                Text(vm.frameLabel).monospacedDigit()
                Spacer()
                Button { vm.stepFrames(1) } label: { Image(systemName: "forward.frame") }
                    .accessibilityLabel("下一帧")
            }
            .buttonStyle(.borderless)
            Slider(value: Binding(get: { vm.currentTime }, set: { t in
                let fps = max(1,vm.project.frameRate)
                vm.scrub(to: (t * fps).rounded() / fps)
            }), in: 0...max(0.001, vm.project.duration))
            .accessibilityLabel("父级动画时间")
        } header: { Text("实时骨架") } footer: {
            Text("蓝色为当前骨骼，橙色为活动父级。虚线连接两者。")
        }
    }

    private func controls(_ b: Bone) -> some View {
        Section {
            Toggle("跳过 IK，保留 FK 旋转", isOn: Binding(get: { b.ikLocked == true }, set: { value in
                run(.lock(bone: b.id, locked: value))
            }))
            .accessibilityIdentifier("boneSpace.lock")
            Picker("切换到", selection: $destination) {
                Text("世界坐标 · 放手").tag(nil as UUID?)
                ForEach(bones.filter { $0.id != b.id }) { parent in
                    Text(parent.name).tag(Optional(parent.id))
                }
            }
            .accessibilityIdentifier("boneSpace.destination")
            Button("在当前帧切换，保持姿势") {
                run(.parent(bone: b.id, parent: destination))
            }
            .accessibilityIdentifier("boneSpace.set")
            Button("放手，切到世界坐标") {
                run(.parent(bone: b.id, parent: nil))
            }
            .accessibilityIdentifier("boneSpace.release")
            Button("切回绑定父级：" + name(b.parentID)) {
                run(.parent(bone: b.id, parent: b.parentID))
            }
            .accessibilityIdentifier("boneSpace.restore")
        } footer: {
            Text("切换时保持位置、角度与缩放，此后跟随新父级。跳过 IK 作用于整段，仍可手动旋转。实时 IK 请在整条链的根骨上换父级。")
        }
    }

    private func simultaneous(_ b:Bone) -> some View {
        Section("同帧交接") {
            Picker("第二根骨骼",selection:$secondBone) {
                Text("不选择").tag(nil as UUID?)
                ForEach(bones.filter { $0.id != b.id }) { item in
                    Text(item.name).tag(Optional(item.id))
                }
            }
            .onChange(of:secondBone) { _, id in
                secondParent = vm.project.bone(id)?.activeParentID(at:vm.currentTime)
            }
            if let second = secondBone,second != b.id {
                Picker("第二根的新父级",selection:$secondParent) {
                    Text("世界坐标").tag(nil as UUID?)
                    ForEach(bones.filter { $0.id != second }) { item in
                        Text(item.name).tag(Optional(item.id))
                    }
                }
                Button("同步切换两根，保持姿势") {
                    do {
                        try vm.applyParentBatch([.init(boneID:b.id,parentID:destination),
                                                 .init(boneID:second,parentID:secondParent)])
                        refresh()
                    } catch { problem = error.localizedDescription }
                }
                .accessibilityIdentifier("boneSpace.batch")
            }
            Text("第一根使用上方的切换目标。两根共享同一帧，验证最终关系后一次撤销。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func keys(_ b: Bone) -> some View {
        if let cuts = b.parentCuts {
            Section("父级键 · \(cuts.count)") {
                ForEach(cuts, id: \.time) { cut in
                    HStack {
                        Button { vm.scrub(to: cut.time) } label: {
                            Text(String(format: "%.4f s · %@", cut.time, name(cut.parentID))).monospacedDigit()
                        }
                        .disabled(cut.time > vm.project.duration)
                        Spacer()
                        Button(role: .destructive) { run(.removeParent(bone: b.id, time: cut.time)) } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("删除父级键")
                        .accessibilityIdentifier("boneSpace.remove")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}

private struct BoneSpacePreview: View {
    let pose: Pose
    let focus: Bone
    var body: some View {
        Canvas { ctx, size in
            let active = pose.project.bones.filter { pose.boneWorld[$0.id] != nil && !$0.isIKTarget }
            guard !active.isEmpty else { return }
            let box = Rect.bounding(points: active.flatMap { [pose.boneHead($0), pose.boneTail($0)] })
            let w = Double(size.width), h = Double(size.height)
            let scale = max(0, min((w - 20) / max(box.width, 1), (h - 20) / max(box.height, 1)))
            func screen(_ p: Vec2) -> CGPoint {
                let q = (p - box.center) * scale
                return CGPoint(x: q.x + w / 2, y: q.y + h / 2)
            }
            let parent = focus.activeParentID(at: pose.time)
            if let b = pose.project.bone(parent) {
                var line = Path()
                line.addLines([screen(pose.boneHead(focus)), screen(pose.boneHead(b))])
                ctx.stroke(line, with: .color(.orange), style: StrokeStyle(lineWidth: 1.4, dash: [4, 4]))
            }
            for b in active {
                let isFocus = b.id == focus.id
                let color: Color = isFocus ? .blue : b.id == parent ? .orange : .secondary.opacity(0.45)
                var line = Path()
                let a = screen(pose.boneHead(b))
                line.addLines([a, screen(pose.boneTail(b))])
                let width: CGFloat = isFocus || b.id == parent ? 5 : 2
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: a.x - width, y: a.y - width, width: width * 2, height: width * 2)), with: .color(color))
            }
        }
    }
}

private struct RigControlLabelForm: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let bone:Bone
    @State private var label:String
    @State private var color:String
    @State private var branch = false
    @State private var problem = ""

    init(bone:Bone) {
        self.bone = bone
        _label = State(initialValue:bone.controlLabel ?? "")
        _color = State(initialValue:bone.colorHex)
    }

    var body:some View {
        NavigationStack {
            Form {
                Section("控制骨 · " + bone.name) {
                    TextField("标牌（留空移除）",text:$label).accessibilityIdentifier("boneLabel.title")
                    TextField("#RRGGBB",text:$color).autocorrectionDisabled().textInputAutocapitalization(.characters)
                        .accessibilityIdentifier("boneLabel.color")
                    HStack {
                        ForEach(["#5AC8FA","#0CD59D","#FFCA3A","#FF8548","#ED639C","#A689FC"],id:\.self) { hex in
                            Button { color = hex } label: {
                                Circle().fill(Theme.bone(hex)).frame(width:28,height:28)
                                    .overlay { if color.uppercased() == hex { Image(systemName:"checkmark").foregroundStyle(.black) } }
                            }.buttonStyle(.plain).accessibilityLabel(hex)
                        }
                    }
                    Toggle("覆盖整个分支的标牌和颜色",isOn:$branch)
                    Text("仅显示在骨骼面板与画布。清空标牌不会重命名骨骼，也不会清除颜色或改动关键帧。").font(.footnote)
                    if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
                }
            }
            .navigationTitle("标牌与骨色")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("应用") {
                        do { try vm.setRigLabel(bone:bone.id,label:label,color:color,branch:branch); dismiss() }
                        catch { problem = error.localizedDescription }
                    }.accessibilityIdentifier("boneLabel.apply")
                }
            }
        }
    }
}
