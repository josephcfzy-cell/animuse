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
    @State private var editingHandle:UUID?
    @State private var mixTargets:[IKChain.Target] = []
    @State private var fadeSeconds = 0.0
    @State private var fadeCurve:IKChain.Fade.Curve = .smooth
    @State private var problem: String?
    @State private var confirmDetach = false
    @State private var confirmBake = false
    @State private var bakeJob: Task<(Project, Int), Error>?

    private var tips: [Bone] {
        vm.project.orderedBones.filter { tip in
            !tip.isIKTarget && vm.project.ikJoints(for: tip, length: 2).count == 2
        }
    }
    private var tip: Bone? { vm.project.bone(selected) }

    @ViewBuilder private var chainConfiguration: some View {
        Section("控制链") {
            Picker("末端骨骼", selection: $selected) {
                ForEach(tips) { b in
                    Text(b.name + (b.ikChain == nil ? "" : " · IK")).tag(Optional(b.id))
                }
            }
            .accessibilityIdentifier("chainIK.tip")
            if let tip {
                Stepper("向上包含 \(count) 段", value: $count, in: 2...maxCount(tip))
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
    }

    @ViewBuilder private var chainPlayback: some View {
        if let tip, let cfg = tip.ikChain {
            let pose = vm.pose
            let active = tip.ikTargets(at:vm.currentTime)
            preview(tip,cfg,pose)
            if pose.inactiveBoneIDs.contains(tip.id) {
                Text("此角度未激活。请先移动到该角度有效的帧。").foregroundStyle(.secondary)
            } else {
                if active.count > 1 {
                    Section("当前参与牵引的手柄") {
                        Picker("编辑哪一个手柄",selection:$editingHandle) {
                            ForEach(active) { item in
                                let name = vm.project.bone(item.id)?.name ?? "缺失"
                                Text(name + String(format:" %.1f%%",item.weight*100)).tag(Optional(item.id))
                            }
                        }.accessibilityIdentifier("chainIK.editHandle")
                    }
                }
                if let handle = vm.project.bone(editingHandle), !pose.inactiveBoneIDs.contains(handle.id) {
                    positionEditor(tip,handle)
                }
                mixEditor(tip,cfg)
                switchEditor(tip,cfg)
                liveEditor(tip)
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

    var body: some View {
        NavigationStack {
            Form {
                if tips.isEmpty {
                    Text("在骨骼面板选择一根根骨骼，添加至少一根子骨骼，再选择末端。")
                        .foregroundStyle(.secondary)
                } else {
                    chainConfiguration
                    chainPlayback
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
                let related = tips.first { $0.ikChain != nil && $0.ikTargets(at:vm.currentTime).contains(where:{ $0.id == id }) }
                let existing = tips.first { $0.id == id }
                let active = tips.first { $0.ikChain != nil }
                selected = existing?.id ?? related?.id ?? active?.id ?? tips.first?.id
                load()
            }
            .onChange(of: selected) { _, _ in load() }
            .onChange(of: editingHandle) { _, _ in loadPosition() }
            .onChange(of: vm.currentTime) { _, _ in load() }
        }
    }

    private func maxCount(_ bone: Bone) -> Int {
        (2...16).reversed().first { vm.project.ikJoints(for: bone, length: $0).count == $0 } ?? 2
    }

    private func load() {
        guard let tip else { return }
        count = tip.ikChain?.count ?? min(3,maxCount(tip))
        influence = tip.ikChain?.influence.value(at: vm.currentTime) ?? 1
        let active = tip.ikTargets(at:vm.currentTime)
        if !active.contains(where:{ $0.id == editingHandle }) { editingHandle = active.first?.id }
        let event = tip.ikChain?.cuts.first { abs($0.time-vm.currentTime) <= 1e-8 }
        mixTargets = event?.targets ?? active
        // The editor accepts relative numbers. For an interpolated list the
        // tiny fading tails may be below the allowed authored minimum.
        if event == nil, let maxWeight = mixTargets.map(\.weight).max(), maxWeight > 0 {
            for i in mixTargets.indices { mixTargets[i].weight = max(0.001,mixTargets[i].weight/maxWeight) }
        }
        fadeSeconds = event?.fade?.duration ?? 0
        fadeCurve = event?.fade?.curve ?? .smooth
        loadPosition()
    }

    private func loadPosition() {
        guard let h = vm.project.bone(editingHandle) else { return }
        let world = vm.pose.boneHead(h)
        x = world.x; y = world.y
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

    private func preview(_ tip: Bone, _ cfg: IKChain, _ pose: Pose) -> some View {
        Section {
            if let goal = pose.ikGoal(tip) {
                let chain = vm.project.ikJoints(for: tip, length: cfg.count).reversed()
                let end = pose.boneTail(tip)
                ChainDrawing(points: chain.map { pose.boneHead($0) } + [end], goal: goal)
                    .frame(height: 144)
                    .accessibilityHidden(true)
                LabeledContent("末端到目标", value: String(format: "%.2f px", end.distance(to: goal)))
                    .font(.footnote.monospacedDigit())
            } else {
                Text("末端或当前牵引手柄不可见，暂不求解。").foregroundStyle(.secondary)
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
            Text("蓝线为关节，红圈为合成目标。目标随各手柄实时移动。超出可达距离、有角度限制或 IK 权重不足 100% 时，两者可能不重合。")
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
            Button("写入当前帧位置") { run(.key(tip:tip.id,position:Vec2(x,y),influence:nil,handle:handle.id)) }
                .accessibilityIdentifier("chainIK.position")
            if [handle.anim.x, handle.anim.y].contains(where: { track in
                track.keys.contains { abs($0.time - vm.currentTime) <= 1e-8 }
            }) {
                Button("移除当前帧位置", role: .destructive) {
                    run(.remove(tip:tip.id,time:vm.currentTime,kind:.position,handle:handle.id))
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

    private func switchEditor(_ tip: Bone, _ cfg: IKChain) -> some View {
        Section {
            LabeledContent("默认手柄", value: vm.project.bone(tip.ikTargetID)?.name ?? "无")
            Button("从当前帧起切换到新手柄") { run(.addHandle(tip: tip.id)) }
                .accessibilityIdentifier("chainIK.addHandle")
            let others = vm.project.bones.filter { $0.isIKTarget && $0.parentID == nil }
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
                        keyRow(cut.time,value:switchLabel(cut),tip:tip.id,kind:.target)
                    }
                }
            }
        } header: { Text("目标切换") } footer: {
            Text("切换帧立即生效。新手柄放在当前末端；旧手柄仍保留全部位移动画。")
        }
    }

    private func switchLabel(_ cut:IKChain.Cut) -> String {
        let names = cut.normalized.map { item in
            let name = vm.project.bone(item.id)?.name ?? "缺失"
            return cut.live ? name + String(format:" %.0f%%",item.weight*100) : name
        }.joined(separator:"、")
        let fade = cut.fade.map { " · \($0.duration)s \($0.curve.title)" } ?? ""
        return names + fade
    }

    private func liveEditor(_ tip:Bone) -> some View {
        let inactive = vm.pose.inactiveBoneIDs
        let choices = vm.project.bones.filter { b in
            b.isIKTarget && b.parentID == nil && !inactive.contains(b.id) &&
            !mixTargets.contains(where:{ $0.id == b.id })
        }
        return Section {
            DisclosureGroup("设置实时牵引与目标过渡") {
                if mixTargets.count > IKChain.targetLimit {
                    Text("过渡中的两组手柄共 \(mixTargets.count) 个。请到过渡结束帧再编辑，单组最多 \(IKChain.targetLimit) 个。")
                        .foregroundStyle(.orange)
                }
                let sum = mixTargets.reduce(0.0) { $0+$1.weight }
                ForEach(mixTargets) { row in
                    HStack {
                        Text(vm.project.bone(row.id)?.name ?? "缺失")
                        Spacer()
                        if sum.isFinite && sum > 0 && row.weight > 0 {
                            Text((row.weight/sum).formatted(.percent.precision(.fractionLength(1))))
                                .font(.caption.monospacedDigit())
                        }
                        TextField("相对权重",value:weight(row.id),format:.number.precision(.fractionLength(0...3)))
                            .textFieldStyle(.roundedBorder).keyboardType(.decimalPad).frame(maxWidth:88)
                            .accessibilityLabel((vm.project.bone(row.id)?.name ?? "手柄") + "的相对权重")
                        Button(role:.destructive) {
                            mixTargets.removeAll { $0.id == row.id }
                        } label: { Image(systemName:"minus.circle") }
                        .buttonStyle(.borderless)
                    }
                }
                if mixTargets.count < IKChain.targetLimit && !choices.isEmpty {
                    Menu("加入已有独立手柄") {
                        ForEach(choices) { h in Button(h.name) { mixTargets.append(.init(id:h.id)) } }
                    }.accessibilityIdentifier("chainIK.addLiveTarget")
                }
                LabeledContent("过渡秒数") {
                    TextField("0 为硬切",value:$fadeSeconds,format:.number.precision(.fractionLength(0...3)))
                        .textFieldStyle(.roundedBorder).keyboardType(.decimalPad).frame(maxWidth:104)
                }
                if fadeSeconds > 0 {
                    Picker("过渡曲线",selection:$fadeCurve) {
                        Text("线性").tag(IKChain.Fade.Curve.linear)
                        Text("平滑").tag(IKChain.Fade.Curve.smooth)
                    }.pickerStyle(.segmented)
                }
                Button("写入当前帧实时牵引") {
                    let fade:IKChain.Fade? = fadeSeconds > 0 ? .init(duration:fadeSeconds,curve:fadeCurve) : nil
                    run(.liveTargets(tip:tip.id,targets:mixTargets,fade:fade))
                }
                .disabled(!IKChain.Cut.valid(mixTargets) || (fadeSeconds != 0 && !(0.001...60).contains(fadeSeconds)))
                .accessibilityIdentifier("chainIK.liveTargets")
            }
        } header: { Text("实时多目标") } footer: {
            Text("相对权重如 1 和 3 等于 25% 和 75%。过渡从当前帧开始；0 秒为硬切。它不修改独立的 FK/IK 强度。")
        }
    }

    private func weight(_ id:UUID) -> Binding<Double> {
        Binding(get:{ mixTargets.first(where:{ $0.id == id })?.weight ?? 1 },set:{ value in
            if let index = mixTargets.firstIndex(where:{ $0.id == id }) { mixTargets[index].weight = value }
        })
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
