import SwiftUI

struct BonesPanel: View {
    @EnvironmentObject var vm: AppModel
    @State private var renameText = ""
    @State private var renameTarget: UUID?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label2(text: "骨骼 · 点选后在画布上拖动")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { vm.addBone(childOf: vm.selection.boneID) } label: {
                    Label(vm.selection.boneID == nil ? "根骨骼" : "子骨骼", systemImage: "plus").font(.caption)
                }
                .buttonStyle(.bordered)
                if vm.dynamicsBoneCount > 0 {
                    Button { vm.bakePhysics() } label: { Label(vm.baking ? "烘焙中…" : "烘焙物理 (\(vm.dynamicsBoneCount))", systemImage: "wind") }.font(.caption)
                        .disabled(vm.baking)
                        .buttonStyle(.bordered).tint(Theme.green)
                }
                if vm.selectedBone != nil {
                    Button(role: .destructive) { vm.deleteSelected() } label: { Image(systemName: "trash") }
                        .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            List {
                ForEach(vm.project.orderedBones) { bone in
                    row(bone)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            if let b = vm.selectedBone {
                controls(b)
            }
            if !vm.project.smartBoneList.isEmpty {
                Divider2()
                HStack(spacing: 8) {
                    Label2(text: "智能骨骼")
                    ForEach(vm.project.smartBoneList) { sb in
                        Chip(text: sb.name) {}
                            .contextMenu { Button("删除", role: .destructive) { vm.deleteSmartBone(sb.id) } }
                    }
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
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
        while let p = cur.parentID.flatMap({ vm.project.bone($0) }), !seen.contains(p.id) {
            seen.insert(p.id); d += 1; cur = p
        }
        return d
    }

    private func row(_ bone: Bone) -> some View {
        let selected = vm.selection.boneID == bone.id
        let hasKeys = !bone.anim.isEmpty
        return HStack(spacing: 8) {
            Text("").frame(width: CGFloat(depth(bone)) * 16, height: 1)
            if depth(bone) > 0 {
                Image(systemName: "arrow.turn.down.right").font(.caption2).foregroundStyle(Theme.secondary)
            }
            Circle().fill(Theme.bone(bone.colorHex)).frame(width: 12, height: 12)
                .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
            VStack(alignment: .leading, spacing: 1) {
                Text(bone.name).font(.subheadline).foregroundStyle(Theme.text).lineLimit(1)
                if !bone.tags.isEmpty {
                    Text(bone.tags.joined(separator: " · ")).font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer()
            if hasKeys {
                Image(systemName: "key.fill").font(.caption2).foregroundStyle(Theme.accent)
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
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { vm.selectBone(bone.id); vm.deleteSelected() } label: { Label("删除", systemImage: "trash") }
            Button { renameText = bone.name; renameTarget = bone.id } label: { Label("重命名", systemImage: "pencil") }.tint(Theme.blue)
        }
    }

    private func controls(_ b: Bone) -> some View {
        VStack(spacing: 8) {
            Divider2()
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
                        Button { vm.clearIKTarget(for: b) } label: { Label("移除 IK 手柄", systemImage: "scope") }.font(.caption).buttonStyle(.bordered)
                        Button { if let t = vm.project.bone(b.ikTargetID!) { vm.selection = .bone(t.id) } } label: { Label("选中手柄", systemImage: "hand.point.up.left") }.font(.caption).buttonStyle(.bordered)
                    }
                }
                Button { vm.addBone(childOf: b.id) } label: { Label("加子骨骼", systemImage: "plus") }.font(.caption).buttonStyle(.bordered)
            }
            .padding(.horizontal, 12)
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
