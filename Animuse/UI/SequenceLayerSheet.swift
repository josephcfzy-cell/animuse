import SwiftUI

/// All drags edit a private copy. Only the exact reviewed draft can be applied.
@MainActor
struct SequenceLayerSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    private let original: Project
    private let epoch: UUID
    private let revision: Int
    @State private var draft: Project
    @State private var target: UUID?
    @State private var action: LayerSequencer.Command = .layer
    @State private var entry: String
    @State private var reviewed: Int
    @State private var report = ""
    @State private var issue: String?

    init(project: Project, epoch: UUID, revision: Int, selected: UUID?, frame: Int) {
        self.original = project
        self.epoch = epoch
        self.revision = revision
        _draft = State(initialValue: project)
        _target = State(initialValue: selected ?? project.sortedLayers.first?.id)
        _entry = State(initialValue: String(frame))
        _reviewed = State(initialValue: frame)
    }

    private var fresh: Bool {
        vm.documentEpoch == epoch && vm.revision == revision && vm.project == original
    }

    private func preview(_ command: LayerSequencer.Command, id: UUID?, at frame: Int?) {
        guard fresh, let id, let frame else {
            issue = fresh ? "请选择图层并输入有效的整帧。" : LayerSequencer.Problem.stale.localizedDescription
            return
        }
        do {
            var copy = draft
            report = try LayerSequencer.apply(command, layer: id, frame: frame, in: &copy)
            draft = copy
            reviewed = frame
            issue = nil
        } catch { issue = error.localizedDescription }
    }

    private func block(_ layer: Layer) -> some View {
        let isSelected = target == layer.id
        let spans = LayerSequencer.spans(layer, in: draft)
        let duration = max(0.00001, draft.duration)
        let indicator = draft.frameClock.seconds(reviewed)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                target = layer.id
            } label: {
                Label(layer.name, systemImage: isSelected ? "checkmark.circle.fill" : "circle")
            }.buttonStyle(.borderless)
            Text(LayerSequencer.summary(layer, in: draft)).font(.caption).foregroundStyle(.secondary)
            GeometryReader { proxy in
                Canvas { context, size in
                    let unit = size.width / CGFloat(duration)
                    let color: Color = isSelected ? .accentColor : .secondary
                    for span in spans {
                        let x = CGFloat(span.lowerBound) * unit
                        let width = max(1, CGFloat(span.upperBound - span.lowerBound) * unit)
                        let rect = CGRect(x: x, y: 5, width: width, height: size.height - 10)
                        context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(color.opacity(0.75)))
                    }
                    let cursor = CGRect(x: CGFloat(indicator) * unit, y: 0, width: 1, height: size.height)
                    context.fill(Path(cursor), with: .color(.orange))
                }
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 5).onEnded { drag in
                    let shift = Double(drag.translation.width / max(1, proxy.size.width)) * duration
                    let start = LayerSequencer.span(layer, in: draft).lowerBound
                    guard let frame = Int(exactly: ((start + shift) * draft.frameRate).rounded()) else { return }
                    target = layer.id
                    let command: LayerSequencer.Command = action == .tree || action == .sync || action == .linked ? action : .layer
                    action = command
                    entry = String(frame)
                    preview(command, id: layer.id, at: frame)
                })
            }.frame(height: 32)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(draft.layer(target)?.name ?? "请选择图层")
                    Picker("操作", selection: $action) {
                        ForEach(LayerSequencer.Command.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.accessibilityIdentifier("sequence.operation")
                    TextField("目标帧（从 0 开始）", text: $entry).keyboardType(.numberPad)
                        .accessibilityIdentifier("sequence.frame")
                    Button("预览此步") { preview(action, id: target, at: Int(entry)) }
                        .disabled(!fresh).accessibilityIdentifier("sequence.preview")
                    if !fresh { Text(LayerSequencer.Problem.stale.localizedDescription).foregroundStyle(.red) }
                    if let issue { Text(issue).foregroundStyle(.red) }
                    if !report.isEmpty { Text(report).font(.callout) }
                    Button("重置全部预览") {
                        draft = original
                        report = ""
                        issue = nil
                    }
                } footer: {
                    Text("可连续预览，应用时合并为一步。拖动色条移动单层；选“移动整组”后拖动包含下级。色条表示本层的可见时段，不含父层遮挡。有声电影选“移动音画”同步移原声。“移动联动组”还包含下级、共享曲线、动作关联层及配对原声，应用前请核对同移名单。移动声音后请重新应用混音。")
                }
                Section("时间块 · \(draft.frameClock.label) fps") {
                    ForEach(draft.sortedLayers) { layer in block(layer) }
                }
            }
            .navigationTitle("时间序列器").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用预览") {
                        guard fresh, draft != original, issue == nil else { return }
                        vm.pause()
                        vm.mutate(label: "时间块", coalesce: 0) { $0 = draft }
                        vm.scrub(to: draft.frameClock.seconds(reviewed))
                        dismiss()
                    }.disabled(!fresh || issue != nil || draft == original)
                        .accessibilityIdentifier("sequence.apply")
                }
            }
        }
    }
}
