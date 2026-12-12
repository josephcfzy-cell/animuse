import SwiftUI

/// The diagnostic log as it grows: every request, what the brain answered, what was applied, exports,
/// imports, speech and errors. Copy or share it when something on the phone needs explaining.
struct DiagLogSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [DiagLog.Entry] = []
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if lines.isEmpty {
                            Text("还没有记录。\n说一句话、导出一次，这里就会有内容。")
                                .font(.subheadline).foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 60)
                                .multilineTextAlignment(.center)
                                .accessibilityIdentifier("diag.empty")
                        }
                        ForEach(Array(lines.reversed())) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(entry.stamp).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary)
                                    Text(entry.category).font(.caption2.weight(.semibold)).foregroundStyle(colour(entry.category))
                                }
                                Text(entry.message).font(.caption.monospaced()).foregroundStyle(Theme.text)
                                    .textSelectionEnabled(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .id(entry.id)
                            Divider()
                        }
                    }
                    .padding(.bottom, 20)
                }
                .background(Theme.background)
                .onAppear(perform: reload)
            }
            // The log keeps growing while this is open.
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    reload()
                }
            }
            .navigationTitle("诊断日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        UIPasteboard.general.string = DiagLog.shared.text
                        copied = true
                    } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                        .accessibilityLabel("复制").accessibilityIdentifier("diag.copy")
                    ShareLink(item: DiagLog.shared.fileURL) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("分享").accessibilityIdentifier("diag.share")
                    Button(role: .destructive) {
                        DiagLog.shared.clear()
                        reload()
                    } label: { Image(systemName: "trash") }
                        .accessibilityLabel("清空").accessibilityIdentifier("diag.clear")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func reload() {
        let now = DiagLog.shared.lines
        if now.map(\.id) != lines.map(\.id) { lines = now }
    }

    private func colour(_ category: String) -> Color {
        if category.hasPrefix("错误") { return Theme.red }
        if category == "执行" || category == "回复" { return Theme.green }
        return Theme.accent
    }
}
