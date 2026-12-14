import SwiftUI

struct TraceGuideSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var editingPast = true

    private var placement: Binding<TracePlacement> {
        editingPast ? $vm.traceSettings.past : $vm.traceSettings.future
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("描摹取样") {
                    Toggle("显示洋葱皮", isOn: $vm.onionSkin)
                    Picker("参考", selection: $vm.traceSettings.mode) {
                        ForEach(TraceMode.allCases) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("trace.mode")
                    if vm.traceSettings.mode == .selectedKeys && vm.selection.boneID == nil && vm.selection.layerID == nil {
                        Text("先在画布、骨骼或图层面板选一个对象。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Toggle("过去的参考", isOn: $vm.traceSettings.pastVisible)
                    Toggle("将来的参考", isOn: $vm.traceSettings.futureVisible)
                    Stepper("每侧最多 \(vm.onionFrames) 张", value: $vm.onionFrames, in: 1...6)
                    slider("默认不透明度", value: $vm.onionOpacity, range: 0.05...1, step: 0.05)
                }
                TraceAppearancePanel()
                Section("独立定位") {
                    Picker("调整哪一侧", selection: $editingPast) {
                        Text("过去").tag(true)
                        Text("将来").tag(false)
                    }
                    .pickerStyle(.segmented)
                    slider("位置 X", value: placement.x, range: -1200...1200, step: 4)
                    slider("位置 Y", value: placement.y, range: -1200...1200, step: 4)
                    slider("旋转", value: placement.degrees, range: -180...180, step: 1)
                    slider("比例", value: placement.zoom, range: 0.25...3, step: 0.05)
                    Button("复位这一侧") { placement.wrappedValue = TracePlacement() }
                }
                Text("位移、旋转和缩放只作用于参考影像，不更改时间轴，不随工程保存或导出。切换工程时复位。单独配色保存在当前工程的编辑偏好，不进成片。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("移位描摹")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(title) · \(String(format: step < 1 ? "%.2f" : "%.0f", value.wrappedValue))")
                .font(.caption.monospacedDigit())
            Slider(value: value, in: range, step: step) { Text(title) }
        }
    }
}
