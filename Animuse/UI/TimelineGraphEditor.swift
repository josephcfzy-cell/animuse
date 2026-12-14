import SwiftUI

/// The graph is a reversible draft. Only Apply touches project history.
struct TimelineGraphEditor: View {
    let draft: TimelineGraphDraft
    let commit: (Double) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var raw: String
    @State private var stale = false
    @FocusState private var enteringNumber: Bool

    init(draft: TimelineGraphDraft, commit: @escaping (Double) -> Bool) {
        self.draft = draft
        self.commit = commit
        _raw = State(initialValue: String(draft.original.value))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(draft.title).font(.headline).lineLimit(2)
                    Text(String(format: "%.4f 秒 · 原值 %.4f", draft.original.time, draft.original.value))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    chart
                    HStack {
                        Text("数值")
                        TextField("输入数值", text: $raw)
                            .textFieldStyle(.roundedBorder).font(.body.monospacedDigit())
                            .keyboardType(.numbersAndPunctuation).focused($enteringNumber)
                            .accessibilityIdentifier("timeline.graph.value")
                        Button("复原") { raw = String(draft.original.value) }
                    }
                    if stale {
                        Text("原关键帧已更改，请关闭后重新选择。").font(.footnote).foregroundStyle(Theme.red)
                    } else if draft.parse(raw) == nil {
                        let range = draft.ref.row.valueRange
                        Text(String(format: "请输入 %.2f 至 %.2f 之间的数字。", range.lowerBound, range.upperBound))
                            .font(.footnote).foregroundStyle(Theme.red)
                    }
                    Text("上下拖动曲线区域，或直接输入数值。仅编辑当前主关键帧；图中显示相邻原始曲线，不含修饰器与约束。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(18)
            }
            .navigationTitle("数值曲线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        guard let value = draft.parse(raw) else { return }
                        if commit(value) { dismiss() } else { stale = true }
                    }
                    .disabled(stale || draft.parse(raw) == nil)
                    .accessibilityIdentifier("timeline.graph.apply")
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    private var chart: some View {
        let value = draft.parse(raw) ?? draft.original.value
        let minY = draft.values.lowerBound, maxY = draft.values.upperBound
        let minX = draft.times.lowerBound, maxX = draft.times.upperBound
        return GeometryReader { geo in
            Canvas { ctx, size in
                func point(_ p: Vec2) -> CGPoint {
                    let dx = (p.x - minX) / (maxX - minX)
                    let dy = (maxY - p.y) / (maxY - minY)
                    return CGPoint(x: CGFloat(dx) * size.width, y: CGFloat(dy) * size.height)
                }
                var grid = Path()
                for i in 1...5 {
                    let dx = size.width * CGFloat(i) / 6
                    let dy = size.height * CGFloat(i) / 6
                    grid.move(to: CGPoint(x: dx, y: 0)); grid.addLine(to: CGPoint(x: dx, y: size.height))
                    grid.move(to: CGPoint(x: 0, y: dy)); grid.addLine(to: CGPoint(x: size.width, y: dy))
                }
                ctx.stroke(grid, with: .color(Theme.stroke))
                func curve(_ v: Double) -> Path {
                    var path = Path()
                    for (i, p) in draft.points(value: v).enumerated() {
                        if i == 0 { path.move(to: point(p)) } else { path.addLine(to: point(p)) }
                    }
                    return path
                }
                ctx.stroke(curve(draft.original.value), with: .color(Theme.secondary), style: StrokeStyle(lineWidth: 1.3, dash: [4, 4]))
                ctx.stroke(curve(value), with: .color(Theme.blue), lineWidth: 2.2)
                for k in draft.track.keys {
                    let active = k.id == draft.ref.keyID
                    let q = point(Vec2(k.time, active ? value : k.value))
                    let r: CGFloat = active ? 6 : 3
                    let centerY = max(r, min(size.height - r, q.y))
                    let dot = CGRect(x: max(0, q.x - r), y: centerY - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: dot), with: .color(active ? Theme.accent : Theme.secondary))
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1).onChanged { event in
                enteringNumber = false
                let normalized = Double(event.location.y / max(1, geo.size.height))
                let edited = maxY - max(0, min(1, normalized)) * (maxY - minY)
                let range = draft.ref.row.valueRange
                raw = String(format: "%.5f", max(range.lowerBound, min(range.upperBound, edited)))
            })
            .accessibilityHidden(true)
        }
        .frame(height: 188)
    }
}
