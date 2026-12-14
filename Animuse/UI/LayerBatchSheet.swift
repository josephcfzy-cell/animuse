import SwiftUI

struct LayerBatchSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let ids: [UUID]
    let primary: UUID

    @State private var dx = "0"
    @State private var dy = "0"
    @State private var degrees = "0"
    @State private var scale = "1"
    @State private var staged: Staged?
    @State private var status = ""
    private struct Staged {
        let epoch: UUID
        let revision: Int
        let time: Double
        let delta: Vec2
        let degrees: Double
        let scale: Double
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(vm.project.layer(primary)?.name ?? "图层已移除").font(.headline)
                    Text("主选支点 · \(ids.count) 个选中图层 · \(vm.frameLabel)")
                    DisclosureGroup("显示选区") {
                        ForEach(ids, id: \.self) { id in Text(vm.project.layer(id)?.name ?? "图层已移除") }
                    }
                } footer: {
                    Text("父层与子层同时选中时，只对父层写键，子层只随父层变换一次。坐标为画布像素，不受摄影机缩放影响。")
                }
                Section {
                    field("水平位移", text: $dx)
                    field("垂直位移", text: $dy)
                    field("旋转（度）", text: $degrees)
                    field("整体缩放", text: $scale)
                    Button("检查变换") { preview() }.accessibilityIdentifier("layers.batch.preview")
                    if staged != nil {
                        Button("写入当前帧") { commit() }.accessibilityIdentifier("layers.batch.commit")
                    }
                    if !status.isEmpty { Text(status).font(.footnote) }
                }
            }
            .navigationTitle("多选图层变换")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
        .onChange(of:[dx, dy, degrees, scale]) { _,_ in staged = nil; status = "" }
        .onChange(of:vm.revision) { _,_ in staged = nil; status = "" }
        .onChange(of:vm.currentTime) { _,_ in staged = nil; status = "" }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title,text:text).multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation).monospacedDigit()
        }
    }

    private func preview() {
        func d(_ text: String) throws -> Double {
            guard let n = Double(text.replacingOccurrences(of:",",with:".")), n.isFinite else { throw LayerBatch.Problem.numeric }
            return n
        }
        do {
            let t = vm.currentTime, delta = Vec2(try d(dx),try d(dy)), r = try d(degrees), s = try d(scale)
            var copy = vm.project
            let n = try LayerBatch.apply(ids:ids,primary:primary,delta:delta,rotation:r,scale:s,time:t,in:&copy)
            if n > 0 {
                staged = Staged(epoch:vm.documentEpoch,revision:vm.revision,time:t,delta:delta,degrees:r,scale:s)
                status = "将为 \(n) 个图层写入变换键。其他层级结构不改。"
            } else { staged = nil; status = "选区无变化。" }
        } catch { staged = nil; status = error.localizedDescription }
    }

    private func commit() {
        guard let staged, staged.revision == vm.revision, staged.epoch == vm.documentEpoch else {
            self.staged = nil; status = "工程已更改，请重新检查。"; return
        }
        do {
            try vm.transformSelectedLayers(ids:ids,primary:primary,delta:staged.delta,rotation:staged.degrees,
                                            scale:staged.scale,time:staged.time)
            dismiss()
        } catch { self.staged = nil; status = error.localizedDescription }
    }
}
