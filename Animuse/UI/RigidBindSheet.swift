import SwiftUI

struct RigidBindSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID:UUID
    @State private var selected = [UUID]()
    @State private var epoch:UUID?
    @State private var errorMessage = ""
    @State private var confirmRestore = false

    var body:some View {
        NavigationStack {
            Form {
                if let layer = vm.project.layer(layerID) {
                    Section("当前帧 · "+vm.frameLabel) { Text(layer.name) }
                    if !layer.hasPoseOffsets {
                        Section("选 1 根刚性绑定，或 2–4 根平滑绑定") {
                            ForEach(vm.project.orderedBones.filter { !$0.isIKTarget &&
                                !$0.tags.contains("local-rig:pin") && !$0.tags.contains("local-rig:anchor") }) { b in
                                Button {
                                    if let i = selected.firstIndex(of:b.id) { selected.remove(at:i) }
                                    else if selected.count < 4 { selected.append(b.id) }
                                } label: {
                                    Label(b.name,systemImage:selected.contains(b.id) ? "checkmark.circle.fill" : "circle")
                                }.disabled(!selected.contains(b.id) && selected.count >= 4)
                            }
                        }
                        Text("记录各骨骼当前姿势的逆变换，让此帧保持原样，其他帧按骨骼相对运动变形。局部针骨继续生效。").font(.footnote)
                        Button("以当前姿势绑定") {
                            if selected.count == 1, let bone = selected.first { commit(.capture(layer:layerID,bone:bone,time:vm.currentTime)) }
                            else { commit(.smooth(layer:layerID,bones:selected,time:vm.currentTime)) }
                        }.disabled(!(1...4).contains(selected.count)).accessibilityIdentifier("rigidBind.capture")
                    } else {
                        Text(layer.skinBaseIDs.compactMap { vm.project.bone($0)?.name }.joined(separator:"、"))
                        Button("解除姿态偏移",role:.destructive) { confirmRestore = true }
                    }
                }
                if !errorMessage.isEmpty { Text(errorMessage).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle("姿态偏移绑定")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
            .confirmationDialog("解除普通骨骼偏移并丢弃该绑定的手绘权重，保留原稿和局部针骨。",isPresented:$confirmRestore) {
                Button("解除绑定",role:.destructive) { commit(.clear(layer:layerID)) }
            }
            .onAppear { epoch = vm.documentEpoch }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }
    private func commit(_ edit:RigidBindEdit.Edit) {
        guard epoch == vm.documentEpoch else { dismiss(); return }
        do { try vm.editRigidBind(edit); dismiss() }
        catch { errorMessage = error.localizedDescription }
    }
}
