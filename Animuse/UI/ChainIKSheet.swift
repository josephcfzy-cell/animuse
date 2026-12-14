import SwiftUI

/// Live world-space view of a chain, including its miss distance. Keep the
/// numerical editor independent of stage zoom, pan and camera projection.
struct ChainIKSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: UUID?
    @State private var count = 3
    @State private var x = 0.0
    @State private var y = 0.0
    @State private var influence = 1.0
    @State private var problem: String?
    @State private var confirmDetach = false
    @State private var confirmBake = false
    @State private var bakeJob: Task<(Project, Int), Error>?

    private var tips: [Bone] {
        vm.project.orderedBones.filter { tip in
            !tip.isIKTarget && vm.project.ikJoints(for: tip, length: 3).count == 3
        }
    }
    private var tip: Bone? { vm.project.bone(selected) }

    var body: some View {
        NavigationStack {
            Form {
                if tips.isEmpty {
                    Text("在骨骼面板选择一根根骨骼，连续添加至少两根子骨骼，再选择末端。")
                        .foregroundStyle(.secondary)
                } else {
                    Section("控制链") {
                        Picker("末端骨骼", selection: $selected) {
                            ForEach(tips) { b in
                                Text(b.name + (b.ikChain == nil ? "" : " · IK")).tag(Optional(b.id))
                            }
                        }
                        .accessibilityIdentifier("chainIK.tip")
                        if let tip {
                            Stepper("向上包含 \(count) 段", value: $count, in: 3...maxCount(tip))
                            let chain = vm.project.ikJoints(for: tip, length: count)
                            Text(chain.reversed().map(\.name).joined(separator: " → "))
                                .font(.footnote).foregroundStyle(.secondary)
                            if tip.ikChain?.count != count {
                                Button(tip.ikChain == nil ? "启用多段 IK" : "应用新链长") {
                                    run(.configure(tip: tip.id, length: count, target: nil))
                                }
                                .accessibilityIdentifier("chainIK.configure")
                            }
                        }
                    }
                    if let tip, let cfg = tip.ikChain, let handle = vm.project.bone(tip.ikHandle(at: vm.currentTime)) {
                        let pose = vm.pose
                        preview(tip, handle, cfg, pose)
                        if pose.inactiveBoneIDs.contains(tip.id) || pose.inactiveBoneIDs.contains(handle.id) {
                            Text("此角度未激活。请先移动到该角度有效的帧。").foregroundStyle(.secondary)
                        } else {
                            positionEditor(tip, handle)
                            mixEditor(tip, cfg)
                            switchEditor(tip, cfg, handle)
                        }
                        Button("烘焙为逐帧 FK 旋转") { confirmBake = true }
                            .accessibilityIdentifier("chainIK.bake")
                            .confirmationDialog("将按工程帧率重写本片段内的关节旋转帧并解除多段 IK。保留所有手柄。可撤销。",
                                                isPresented: $confirmBake, titleVisibility: .visible) {
                                Button("烘焙为 FK") { bake(tip.id) }
                            }
                        Button("解除多段 IK", role: .destructive) { confirmDetach = true }
                            .confirmationDialog("解除控制并移除本链切换、混合关键帧？所有独立手柄和位移动画都会保留。",
                                                isPresented: $confirmDetach, titleVisibility: .visible) {
                                Button("解除控制", role: .destructive) { run(.detach(tip: tip.id)) }
                            }
                    }
                }
            }
            .disabled(bakeJob != nil)
            .scrollDismissesKeyboard(.interactively)
            .interactiveDismissDisabled(bakeJob != nil)
            .onDisappear { bakeJob?.cancel() }
            .overlay {
                if bakeJob != nil {
                    ProgressView("按工程帧率求解…")
                        .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .navigationTitle("多段 IK")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if let job = bakeJob {
                        Button("取消烘焙") { job.cancel() }
                    } else {
                        Button("完成") { dismiss() }
                    }
                }
            }
            .alert("未保存", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("知道了") { problem = nil }
            } message: { Text(problem ?? "") }
            .onAppear {
                let id = vm.selectedBone?.id
                let related = tips.first { $0.ikChain != nil && $0.ikHandle(at: vm.currentTime) == id }
                selected = tips.first { $0.id == id }?.id ?? related?.id ?? tips.first { $0.ikChain != nil }?.id ?? tips.first?.id
                load()
            }
            .onChange(of: selected) { _, _ in load() }
            .onChange(of: vm.currentTime) { _, _ in load() }
        }
    }

    private func maxCount(_ bone: Bone) -> Int {
        (3...16).reversed().first { vm.project.ikJoints(for: bone, length: $0).count == $0 } ?? 3
    }

    private func load() {
        guard let tip else { return }
        count = tip.ikChain?.count ?? 3
        influence = tip.ikChain?.influence.value(at: vm.currentTime) ?? 1
        if let handle = vm.project.bone(tip.ikHandle(at: vm.currentTime)) {
            let goal = vm.pose.boneHead(handle)
            x = goal.x
            y = goal.y
        }
    }

    private func bake(_ id: UUID) {
        guard bakeJob == nil else { return }
        vm.pause()
        let source = vm.project, revision = vm.revision, document = vm.documentEpoch
        let job = Task.detached(priority: .userInitiated) { () throws -> (Project, Int) in
            var copy = source
            let frames = try IK.bakeChain(tipID: id, in: &copy)
            return (copy, frames)
        }
        bakeJob = job
        Task { @MainActor in
            defer { bakeJob = nil }
            do {
                let (baked, frames) = try await job.value
                guard !job.isCancelled else { return }
                guard revision == vm.revision, document == vm.documentEpoch, vm.project == source else {
                    problem = "工程已切换或修改。未覆盖现有编辑，请重新烘焙。"
                    return
                }
                vm.mutate(label: "烘焙多段 IK", coalesce: 0) { $0 = baked }
                vm.selectBone(id)
                vm.showToast("每个关节已写入 \(frames) 个 FK 旋转键")
                dismiss()
            } catch is CancellationError { return }
            catch { problem = error.localizedDescription }
        }
    }

    private func run(_ edit: ChainEdit) {
        do { try vm.applyChainEdit(edit); load() }
        catch { problem = error.localizedDescription }
    }

    private func preview(_ tip: Bone, _ handle: Bone, _ cfg: IKChain, _ pose: Pose) -> some View {
        Section {
            if !pose.inactiveBoneIDs.contains(tip.id) && !pose.inactiveBoneIDs.contains(handle.id) {
                let chain = vm.project.ikJoints(for: tip, length: cfg.count).reversed()
                let goal = pose.boneHead(handle)
                let end = pose.boneTail(tip)
                ChainDrawing(points: chain.map { pose.boneHead($0) } + [end], goal: goal)
                    .frame(height: 144)
                    .accessibilityHidden(true)
                LabeledContent("末端到目标", value: String(format: "%.2f px", end.distance(to: goal)))
                    .font(.footnote.monospacedDigit())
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
            .accessibilityLabel("动画时间")
        } header: { Text("实时姿势") } footer: {
            Text("蓝线为关节，红圈为目标。超过可达距离、有角度限制或混合不足 100% 时，两者可能不重合。")
        }
    }

    private func positionEditor(_ tip: Bone, _ handle: Bone) -> some View {
        Section {
            HStack {
                Text("X")
                TextField("X 坐标", value: $x, format: .number.precision(.fractionLength(0...3)))
                    .accessibilityIdentifier("chainIK.x")
                Text("Y")
                TextField("Y 坐标", value: $y, format: .number.precision(.fractionLength(0...3)))
                    .accessibilityIdentifier("chainIK.y")
            }
            .textFieldStyle(.roundedBorder)
            .keyboardType(.numbersAndPunctuation)
            Button("写入当前帧位置") { run(.key(tip: tip.id, position: Vec2(x, y), influence: nil)) }
                .accessibilityIdentifier("chainIK.position")
            if [handle.anim.x, handle.anim.y].contains(where: { track in
                track.keys.contains { abs($0.time - vm.currentTime) <= 1e-8 }
            }) {
                Button("移除当前帧位置", role: .destructive) {
                    run(.remove(tip: tip.id, time: vm.currentTime, kind: .position))
                }
            }
            Button("选中手柄并返回画布") { vm.selectBone(handle.id); dismiss() }
        } header: { Text("目标坐标 · " + handle.name) } footer: {
            Text("使用画布绝对坐标。也可在画布上拖动手柄。多个控制链共用手柄时，位移会同时影响它们。")
        }
    }

    private func mixEditor(_ tip: Bone, _ cfg: IKChain) -> some View {
        Section {
            HStack {
                Text("FK")
                Slider(value: $influence, in: 0...1, step: 0.01).accessibilityLabel("IK 混合比例")
                Text(String(format: "IK %.0f%%", influence * 100)).monospacedDigit()
            }
            Button("写入当前帧混合比例") { run(.key(tip: tip.id, position: nil, influence: influence)) }
                .accessibilityIdentifier("chainIK.weight")
            if !cfg.influence.keys.isEmpty {
                DisclosureGroup("混合关键帧 · \(cfg.influence.keys.count)") {
                    ForEach(cfg.influence.keys) { key in
                        keyRow(key.time, value: String(format: "IK %.0f%%", key.value * 100),
                               tip: tip.id, kind: .influence)
                    }
                }
            }
        } header: { Text("姿势混合") } footer: {
            Text("0% 保留原始旋转，100% 由目标控制。相邻混合帧之间线性变化。")
        }
    }

    private func switchEditor(_ tip: Bone, _ cfg: IKChain, _ handle: Bone) -> some View {
        Section {
            LabeledContent("默认手柄", value: vm.project.bone(tip.ikTargetID)?.name ?? "无")
            Button("从当前帧起切换到新手柄") { run(.addHandle(tip: tip.id)) }
                .accessibilityIdentifier("chainIK.addHandle")
            let others = vm.project.bones.filter { $0.isIKTarget && $0.id != handle.id && $0.parentID == nil }
            if !others.isEmpty {
                Menu("从当前帧起切换到已有手柄") {
                    ForEach(others) { h in
                        Button(h.name) { run(.retarget(tip: tip.id, handle: h.id)) }
                    }
                }
            }
            if !cfg.cuts.isEmpty {
                DisclosureGroup("目标切换帧 · \(cfg.cuts.count)") {
                    ForEach(cfg.cuts, id: \.time) { cut in
                        keyRow(cut.time, value: vm.project.bone(cut.targetID)?.name ?? "无", tip: tip.id, kind: .target)
                    }
                }
            }
        } header: { Text("目标切换") } footer: {
            Text("切换帧立即生效。新手柄放在当前末端；旧手柄仍保留全部位移动画。")
        }
    }

    private func keyRow(_ time: Double, value: String, tip: UUID, kind: IKChainKey) -> some View {
        HStack {
            Button { vm.scrub(to: time) } label: {
                Text(String(format: "%.4f s · %@", time, value)).monospacedDigit()
            }
            Spacer()
            Button(role: .destructive) {
                run(.remove(tip: tip, time: time, kind: kind))
            } label: { Image(systemName: "trash") }.accessibilityLabel("删除该帧")
        }
        .buttonStyle(.borderless)
    }
}

private struct ChainDrawing: View {
    let points: [Vec2]
    let goal: Vec2

    var body: some View {
        Canvas { ctx, size in
            let box = Rect.bounding(points: points + [goal])
            let w = Double(size.width), h = Double(size.height)
            let s = max(0, min((w - 28) / max(box.width, 1), (h - 28) / max(box.height, 1)))
            func view(_ p: Vec2) -> CGPoint {
                let v = (p - box.center) * s
                return CGPoint(x: w / 2 + v.x, y: h / 2 + v.y)
            }
            func marker(_ p: Vec2, _ r: CGFloat) -> Path {
                let c = view(p)
                return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            }
            var line = Path()
            line.addLines(points.map(view))
            ctx.stroke(line, with: .color(.blue), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            for point in points { ctx.fill(marker(point, 5), with: .color(.primary)) }
            ctx.stroke(marker(goal, 10), with: .color(.pink), lineWidth: 2)
        }
    }
}
