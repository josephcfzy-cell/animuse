import SwiftUI

struct VectorOutlineSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    struct Draft: Identifiable {
        var id: UUID { layer.id }
        let layer: Layer
        let epoch: UUID
        let revision: Int
    }
    let source: Draft
    @State private var selection = 0
    @State private var hex = ""
    @State private var width: Double = 0
    @State private var preservePressureRatio = false
    @State private var message: String?

    private var shapes: [VectorShape] { source.layer.art?.shapes ?? [] }
    private var hasRelativeWidth: Bool {
        shapes.indices.contains(selection) && VectorOutlineEdit.inheritsMohoWidth(shapes[selection],in:vm.project)
    }
    private func restore(_ index: Int) {
        guard shapes.indices.contains(index) else { return }
        hex = shapes[index].strokeHex ?? "#202030"
        width = shapes[index].strokeWidth
        preservePressureRatio = false
        message = nil
    }
    private func apply() {
        guard shapes.indices.contains(selection) else { return }
        do {
            try vm.editVectorOutline(layer: source.layer.id, shape: selection, colorHex: hex,
                                     strokeWidth: width, preservingPressureRatio:preservePressureRatio, epoch: source.epoch, revision: source.revision)
            dismiss()
        } catch { message = error.localizedDescription }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(source.layer.name) {
                    Picker("原始形状", selection: $selection) {
                        ForEach(shapes.indices, id: \.self) { index in
                            Text("形状 \(index+1)").tag(index)
                        }
                    }.accessibilityIdentifier("outline.shape")
                    TextField("描边色 #RRGGBB 或 #RRGGBBAA", text: $hex)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .accessibilityIdentifier("outline.color")
                    LabeledContent("笔宽（像素）") {
                        TextField("笔宽", value: $width, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("outline.width")
                    }
                    if let c = VectorOutlineEdit.rgba(hex) {
                        Capsule().fill(Color(red:c.r,green:c.g,blue:c.b,opacity:c.a))
                            .frame(height: CGFloat(max(3,min(36,abs(width.isFinite ? width : 0)))))
                            .opacity(width > 0 ? 1 : 0.15)
                            .accessibilityLabel("描边色样")
                    }
                    if !hasRelativeWidth, shapes.indices.contains(selection),
                       shapes[selection].strokeWidth > 0, shapes[selection].ink?.stops.isEmpty == false {
                        Toggle("保持压力比例",isOn:$preservePressureRatio)
                            .accessibilityIdentifier("outline.keepPressureRatio")
                    }
                    Text(hasRelativeWidth || preservePressureRatio
                         ? "改线宽时，压力节点按原比例缩放，线宽不能设为 0。改色时，导入的 Moho 单色压力笔触也随色样更新。"
                         : "宽度为 0 时隐藏这条描边，原有锚点与颜色仍保留。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let message { Text(message).foregroundStyle(.red) }
                }
            }
            .onAppear { restore(selection) }
            .onChange(of:selection) { _, index in restore(index) }
            .navigationTitle("编辑形状描边").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用",action:apply).accessibilityIdentifier("outline.commit")
                }
            }
        }
    }
}
