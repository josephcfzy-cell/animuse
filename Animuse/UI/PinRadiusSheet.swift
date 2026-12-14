import SwiftUI

struct PinRadiusSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let boneID:UUID
    @State private var removing = false
    @State private var radius = ""
    @State private var errorMessage = ""
    @State private var epoch:UUID?
    var body:some View {
        NavigationStack {
            Form {
                TextField("作用半径（像素）",text:$radius)
                    .keyboardType(.numbersAndPunctuation)
                if !errorMessage.isEmpty { Text(errorMessage).font(.footnote).foregroundStyle(.red) }
                Button("保存半径") {
                    guard epoch == vm.documentEpoch else { dismiss(); return }
                    guard let r = Double(radius.replacingOccurrences(of:",",with:".")),
                          let layer = vm.project.layers.first(where: { $0.tags.contains("local-rig:weighted") && $0.boundBoneIDs.contains(boneID) }) else {
                        errorMessage = "未找到这个针骨的图层。"; return
                    }
                    do { try vm.editLocalRig(.resizePin(layer:layer.id,id:boneID,radius:r)); dismiss() }
                    catch { errorMessage = error.localizedDescription }
                }.accessibilityIdentifier("localRig.radius.save")
                Button("删除针骨",role:.destructive) { removing = true }
                    .accessibilityIdentifier("localRig.pin.remove")
            }
            .confirmationDialog("删除针骨和它的动画？其他骨骼与权重将保留。",isPresented:$removing) {
                Button("删除针骨",role:.destructive) {
                    guard epoch == vm.documentEpoch else { dismiss(); return }
                    guard let layer = vm.project.layers.first(where: { $0.tags.contains("local-rig:weighted") && $0.boundBoneIDs.contains(boneID) }) else {
                        errorMessage = "未找到这个针骨的图层。"; return
                    }
                    do { try vm.editLocalRig(.removePin(layer:layer.id,id:boneID)); dismiss() }
                    catch { errorMessage = error.localizedDescription }
                }
            }
            .navigationTitle("针骨半径")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                epoch = vm.documentEpoch
                if let pin = vm.project.bone(boneID), let r = LocalRigTools.radius(of:pin) { radius = String(r) }
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }
}
