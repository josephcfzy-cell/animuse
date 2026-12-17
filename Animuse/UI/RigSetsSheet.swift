import SwiftUI

/// The editor is also accessible on a small phone: keep the transport visible while
/// scrolling long skeletons, and leave the canvas visible with the half-height sheet.
struct RigSetsSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage = ""
    @State private var pendingDissolve: RigSet?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                transport
                List {
                    Section {
                        NavigationLink {
                            RigMembersEditor(group: nil, selected: vm.selectedBone)
                        } label: {
                            Label("用已有骨架建组", systemImage: "plus.circle")
                        }
                        .disabled(vm.project.bones.filter { !$0.isIKTarget }.count < 2)
                        .accessibilityIdentifier("rigSets.create")
                        if let source = vm.selectedBone, !source.isIKTarget {
                            NavigationLink {
                                RigDuplicateEditor(source: source)
                            } label: {
                                Label("复制「\(source.name)」为新角度", systemImage: "square.on.square")
                            }
                            .accessibilityIdentifier("rigSets.duplicate")
                        }
                    } footer: {
                        Text("已有两套造型？选各自的起始骨骼建组。只有一套？先在骨骼面板点选部件，再复制出可独立编辑的新角度。")
                    }
                    Section {
                        NavigationLink {
                            GroundedGaitSheet(project: vm.project, selected: vm.selectedBone, time: vm.currentTime)
                        } label: {
                            Label("侧稿接地步态", systemImage: "figure.walk")
                        }
                        .disabled(vm.project.bones.count < 5)
                        .accessibilityIdentifier("rigSets.gait")
                    }
                    ForEach(vm.project.rigSetList) { group in
                        groupSection(group)
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("多角度骨架")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("rigSets.done")
                }
            }
            .alert("无法编辑角度", isPresented: Binding(get: { !errorMessage.isEmpty },
                     set: { if !$0 { errorMessage = "" } })) {
                Button("好", role: .cancel) {}
            } message: { Text(errorMessage) }
            .confirmationDialog("解散角度组？", isPresented: Binding(get: { pendingDissolve != nil },
                     set: { if !$0 { pendingDissolve = nil } }), titleVisibility: .visible,
                     presenting: pendingDissolve) { group in
                Button("解散「\(group.name)」", role: .destructive) { perform(.dissolve(group: group.id)) }
            } message: { group in
                Text("移除这组的 \(group.switches.count) 个切换点。保留所有骨骼、图层和姿势，它们将同时显示。")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .animuseAppearance()
        .tint(Theme.accent)
    }

    private var transport: some View {
        HStack(spacing: 10) {
            Button { step(-1) } label: { Image(systemName: "backward.frame.fill") }
                .accessibilityLabel("上一帧").disabled(vm.currentTime <= 0)
            Slider(value: Binding(get: { vm.currentTime }, set: { vm.scrub(to: (try? vm.project.rigTime($0)) ?? $0) }),
                   in: 0...max(vm.project.duration, 0.001))
                .accessibilityLabel("切换位置")
            Button { step(1) } label: { Image(systemName: "forward.frame.fill") }
                .accessibilityLabel("下一帧").disabled(vm.currentTime >= vm.project.duration)
            Text(vm.frameLabel).font(.caption.monospacedDigit()).fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .animuseGlass(cornerRadius: 18)
        .padding(.horizontal).padding(.vertical, 6)
    }

    private func step(_ n: Int) {
        let fps = max(1,vm.project.frameRate)
        vm.scrub(to: ((vm.currentTime * fps).rounded() + Double(n)) / fps)
    }

    private func perform(_ edit: RigEdit) {
        do { try vm.applyRigEdit(edit) } catch { errorMessage = error.localizedDescription }
    }

    private func groupSection(_ group: RigSet) -> some View {
        let active = group.activeRoot(at: vm.currentTime)
        let path = (try? vm.project.rigContainers(of: group.id)) ?? []
        let nested = !path.isEmpty
        return Section {
            if nested {
                Label(path.map { vm.project.rigDisplayName($0) }.joined(separator: " › "),
                      systemImage: "arrow.turn.down.right").font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(group.rootIDs, id: \.self) { id in
                Button { perform(.set(group: group.id, root: id)) } label: {
                    HStack {
                        Image(systemName: id == active ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(id == active ? Theme.green : Theme.secondary)
                        Text(vm.project.rigDisplayName(id)).foregroundStyle(Theme.text)
                        Spacer()
                        if let facing = vm.project.bone(id)?.rigFacing {
                            Text(facing.title).foregroundStyle(Theme.accent).font(.caption)
                        }
                        if group.initialRootID == id { Text("初始").foregroundStyle(.secondary).font(.caption) }
                        Image(systemName: "key.fill")
                    }
                }
                .accessibilityHint("在当前帧写入此角度，持续到下一切换点")
                .accessibilityIdentifier("rigSets.set." + (vm.project.bone(id)?.name ?? id.uuidString))
            }
            if nested {
                Menu {
                    ForEach(group.rootIDs, id: \.self) { id in
                        Button(vm.project.rigDisplayName(id)) { perform(.expose(group: group.id, root: id)) }
                    }
                } label: { Label("连同上级一起切换", systemImage: "point.3.connected.trianglepath.dotted") }
                .accessibilityIdentifier("rigSets.expose")
            }
            NavigationLink {
                RigTravelEditor(project: vm.project, group: group, time: vm.currentTime)
            } label: { Label("原稿朝向与路径跟随", systemImage: "figure.walk.motion") }
                .accessibilityIdentifier("rigSets.directions")
            if !group.switches.isEmpty {
                DisclosureGroup("切换点 · \(group.switches.count)") {
                    ForEach(group.switches) { cut in
                        keyRow(group, cut)
                    }
                }
            }
            NavigationLink {
                PerspectiveTurnSheet(project: vm.project, group: group, time: vm.currentTime)
            } label: {
                Label("生成透视转身", systemImage: "arrow.triangle.2.circlepath")
            }
            .accessibilityIdentifier("rigSets.turn")
            NavigationLink("编辑成员和初始角度") { RigMembersEditor(group: group, selected: nil) }
            Button("解散角度组", role: .destructive) { pendingDissolve = group }
        } header: {
            Text(group.name)
        } footer: {
            Text("点选仅修改本组。子组可连同上级一起切换；隐藏时保留独立表演。点时间定位，点省略号移动或删除。")
        }
    }

    private func keyRow(_ group: RigSet, _ cut: RigCut) -> some View {
        HStack {
            Button { vm.scrub(to: cut.time) } label: {
                Text(String(format: "%.3fs", cut.time)).font(.caption.monospacedDigit())
            }
            .disabled(cut.time > vm.project.duration)
            Text(vm.project.rigDisplayName(cut.rootID)).lineLimit(1)
            Spacer()
            Menu {
                Button("移到当前帧") { perform(.move(group: group.id, cut: cut.id)) }
                Button("删除切换点", role: .destructive) {
                    perform(.deleteCut(group: group.id, time: cut.time))
                }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 36, height: 36)
            }
            .accessibilityLabel("编辑切换点")
        }
        .buttonStyle(.borderless)
    }
}

private struct RigMembersEditor: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let group: RigSet?
    @State private var name: String
    @State private var roots: [UUID]
    @State private var initial: UUID?
    @State private var errorMessage = ""
    @State private var showRemoval = false

    init(group: RigSet?, selected: Bone?) {
        self.group = group
        let candidate = selected.flatMap { $0.isIKTarget ? nil : $0.id }
        _name = State(initialValue: group?.name ?? "")
        _roots = State(initialValue: group?.rootIDs ?? (candidate.map { [$0] } ?? []))
        _initial = State(initialValue: group?.initialRootID ?? candidate)
    }

    var body: some View {
        Form {
            Section {
                TextField("组名，例如：右臂视角", text: $name).accessibilityIdentifier("rigSets.name")
                if !roots.isEmpty {
                    Picker("初始角度", selection: $initial) {
                        ForEach(roots, id: \.self) { id in
                            Text(vm.project.rigDisplayName(id)).tag(Optional(id))
                        }
                    }
                }
                if !errorMessage.isEmpty { Text(errorMessage).foregroundStyle(Theme.red) }
            } footer: {
                Text("每个角度包含所选骨骼及其所有子骨骼、绑定的图层和独立动画。可以在同一造型里再建立眼睛、手掌等子组；不能跨造型混合建组。")
            }
            Section("选择起始骨骼 · \(roots.count) / 16") {
                ForEach(vm.project.orderedBones.filter { !$0.isIKTarget }) { bone in
                    let on = roots.contains(bone.id)
                    Button { toggle(bone.id) } label: {
                        HStack {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            VStack(alignment: .leading) {
                                Text(vm.project.rigDisplayName(bone.id)).foregroundStyle(Theme.text)
                                if let parent = vm.project.bone(bone.parentID) {
                                    Text("上级 · " + parent.name).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .disabled(!on && roots.count >= 16)
                    .accessibilityIdentifier("rigSets.member." + bone.name)
                }
            }
        }
        .navigationTitle(group == nil ? "建立角度组" : "编辑角度组")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    if group?.rootIDs.contains(where: { !roots.contains($0) }) == true { showRemoval = true }
                    else { save() }
                }
                .disabled(roots.count < 2 || initial == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("rigSets.save")
            }
        }
        .confirmationDialog("移出未勾选的角度？", isPresented: $showRemoval, titleVisibility: .visible) {
            Button("移出并保存", role: .destructive) { save() }
        } message: {
            Text("移出成员的骨骼和绘图仍会保留并单独显示；它们在此组的切换点将移除。")
        }
    }

    private func toggle(_ id: UUID) {
        if roots.contains(id) {
            roots.removeAll { $0 == id }
            if initial == id { initial = roots.first }
        } else {
            roots.append(id)
            if initial == nil { initial = id }
        }
        errorMessage = ""
    }

    private func save() {
        guard let initial else { return }
        do {
            try vm.applyRigEdit(.configure(id: group?.id, name: name, roots: roots, initial: initial))
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct RigDuplicateEditor: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let source: Bone
    @State private var name = ""
    @State private var groupName = ""
    @State private var errorMessage = ""
    @State private var holdAction = false

    var body: some View {
        let group = vm.project.rigSetList.first { $0.rootIDs.contains(source.id) }
        Form {
            Section {
                LabeledContent("复制自", value: vm.project.rigDisplayName(source.id))
                if let group { LabeledContent("添加到", value: group.name) }
                else { TextField("新组名，例如：角色视角", text: $groupName).accessibilityIdentifier("rigSets.newGroup") }
                TextField("新角度骨骼名，例如：侧面", text: $name).accessibilityIdentifier("rigSets.newAngle")
                Toggle("复制动作定格", isOn: $holdAction)
                    .accessibilityIdentifier("rigSets.holdAction")
                if holdAction {
                    if vm.isPlaying { Button("暂停并选定当前帧") { vm.pause() } }
                    if let t = try? vm.project.rigTime(vm.currentTime),
                       let frame = Int(exactly:(t * vm.project.frameRate).rounded()) {
                        LabeledContent("切换帧（从 0 起）", value: String(frame))
                    }
                }
                if !errorMessage.isEmpty { Text(errorMessage).foregroundStyle(Theme.red) }
            } footer: {
                Text(holdAction
                     ? "在当前帧切到副本。只将动作引用驱动的通道替换为各一个可编辑的定格键，其他动画仍会播放。原稿和动作不变，副本不继承后续动作或循环。"
                     : "当前帧将切到副本。复制保留原来的层级、绑定和普通关键帧，图片沿用原素材。不会复制动作引用或自动画出新视角。")
            }
            Button(holdAction ? "定格动作并切换到副本" : "复制并切换") {
                do {
                    if holdAction {
                        try vm.applyRigEdit(.duplicateHeld(root:source.id,name:name,groupName:group?.name ?? groupName))
                    } else {
                        try vm.applyRigEdit(.duplicate(root: source.id, name: name, groupName: groupName))
                    }
                    dismiss()
                } catch { errorMessage = error.localizedDescription }
            }
            .disabled(name.isEmpty || (group == nil && groupName.isEmpty) || (holdAction && vm.isPlaying))
            .accessibilityIdentifier("rigSets.makeCopy")
        }
        .navigationTitle("复制为新角度")
    }
}

private extension Project {
    func rigDisplayName(_ id: UUID) -> String {
        guard let b = bone(id) else { return "未找到骨骼" }
        if bones.contains(where: { $0.id != id && $0.name == b.name }) {
            return b.name + " · " + id.uuidString.prefix(5)
        }
        return b.name
    }
}

private struct RigTravelEditor: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let groupID: UUID
    @State private var driver: UUID?
    @State private var first: Int
    @State private var last: Int
    @State private var threshold = 0.1
    @State private var draft: RigTravelReview?
    @State private var error = ""
    @State private var job: Task<Void, Never>?

    init(project: Project, group: RigSet, time: Double) {
        groupID = group.id
        let fps = min(240, max(1, project.frameRate))
        let count = Int(min(999_999, max(0, project.duration)) * Double(fps))
        let start = min(max(0, count - 1), max(0, Int((min(999_999, max(0, time)) * Double(fps)).rounded())))
        _first = State(initialValue: start)
        _last = State(initialValue: min(start + 3600, count))
        _driver = State(initialValue: project.bone(group.rootIDs.first)?.parentID)
    }

    private var rate: Double { min(240, max(1, vm.project.frameRate)) }
    private var limit: Int { Int(min(999_999, max(0, vm.project.duration)) * rate) }
    private var roots: [Bone] {
        let group = vm.project.rigSetList.first { $0.id == groupID }
        return (group?.rootIDs ?? []).compactMap { vm.project.bone($0) }.filter { !$0.tags.contains("turn:bridge") }
    }

    var body: some View {
        Form {
            Section {
                ForEach(roots) { root in
                    Picker(vm.project.rigDisplayName(root.id), selection: Binding<RigFacing?>(
                        get: { root.rigFacing },
                        set: { value in
                            do {
                                try vm.applyRigEdit(.facing(group: groupID, root: root.id, value: value))
                                error = ""
                            } catch { self.error = error.localizedDescription }
                        })) {
                            Text("未指定").tag(nil as RigFacing?)
                            ForEach(RigFacing.allCases, id: \.self) { angle in
                                Text(angle.title).tag(Optional(angle))
                            }
                        }
                        .accessibilityIdentifier("rigSets.direction." + root.name)
                }
            } header: { Text("标明已有原稿的朝向") }
            footer: { Text("每次选择会保存一个可撤销标记。左右按画面方向，向下为正面、向上为背面。缺少原稿时不会拿正面代替侧面。") }
            .disabled(job != nil || draft != nil)
            Section {
                Picker("公共位移骨", selection: $driver) {
                    Text("请选择").tag(nil as UUID?)
                    ForEach(vm.project.orderedBones) { bone in
                        Text(vm.project.rigDisplayName(bone.id)).tag(Optional(bone.id))
                    }
                }.accessibilityIdentifier("rigSets.travelDriver")
                Stepper("起点 · 第 \(first) 帧", value: $first, in: 0...max(0, limit - 1))
                    .onChange(of: first) { _, n in last = min(limit, max(n + 1, min(n + 3600, last))) }
                Stepper("终点 · 第 \(last) 帧", value: $last, in: (first + 1)...max(first + 1, min(limit, first + 3600)))
                Picker("最小位移 · 像素 / 帧", selection: $threshold) {
                    ForEach([0.01, 0.05, 0.1, 0.5, 1, 2, 5, 10, 20, 50, 100], id: \.self) { n in
                        Text(n.formatted()).tag(n)
                    }
                }
            } header: { Text("按实际位移判断") }
            footer: { Text("先为角色的公共根骨设置移动。静止时保持原方向；不改变走位、步态或已有切换点。若只处理一段，结尾会恢复原造型。") }
            .disabled(job != nil || draft != nil)
            if !error.isEmpty { Text(error).foregroundStyle(Theme.red) }
            if let review = draft { reviewSection(review) }
            else if job != nil {
                ProgressView("正在核对每帧位置…")
                Button("取消检查", role: .cancel) { job?.cancel() }
            } else {
                Button("检查移动方向") { analyze() }
                    .disabled(driver == nil || last <= first || last > limit)
                    .accessibilityIdentifier("rigSets.travelCheck")
            }
        }
        .navigationTitle("方向跟随")
        .onDisappear { job?.cancel() }
    }

    private func reviewSection(_ review: RigTravelReview) -> some View {
        Section("新增 \(review.added.count) 个切换点") {
            if review.added.isEmpty { Text("当前造型已跟随移动方向。") }
            ForEach(review.added.prefix(24)) { key in
                LabeledContent("第 \(Int((key.time * rate).rounded())) 帧",
                               value: vm.project.rigDisplayName(key.rootID))
            }
            if review.added.count > 24 { Text("只显示前 24 个，确认后写入全部。") }
            Button("确认写入") {
                do { try vm.commitRigTravel(review); dismiss() }
                catch { self.error = error.localizedDescription; draft = nil }
            }.disabled(review.added.isEmpty).accessibilityIdentifier("rigSets.travelCommit")
            Button("返回修改", role: .cancel) { draft = nil }
        }
    }

    @MainActor private func analyze() {
        guard let driver, job == nil else { return }
        error = ""
        let source = vm.project, group = groupID, from = Double(first) / rate, to = Double(last) / rate
        let minimum = threshold
        job = Task { @MainActor in
            defer { job = nil }
            let compute = Task.detached(priority: .userInitiated) {
                try RigTravelReview(project: source, group: group, driver: driver, first: from,
                                    last: to, threshold: minimum)
            }
            do {
                let answer = try await withTaskCancellationHandler(operation: { try await compute.value },
                                                                  onCancel: { compute.cancel() })
                if !Task.isCancelled { draft = answer }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
