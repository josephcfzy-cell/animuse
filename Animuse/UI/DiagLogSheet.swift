import SwiftUI

/// The diagnostic log as it grows: every request, what the brain answered, what was applied, exports,
/// imports, speech and errors. Copy or share it when something on the phone needs explaining.
struct DiagLogSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [DiagLog.Entry] = []
    @AppStorage("diagnostics.includeBrief") private var includeBrief = false
    @State private var diskFailed = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            list
                .background(Theme.background)
                .navigationTitle("诊断日志")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { actions }
        }
        .animuseAppearance()
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(alignment:.leading,spacing:6) {
                    Toggle("记录提示词摘要",isOn:$includeBrief)
                    Text("默认只记流程、模型、参数和结果。开启后会保存最多 360 字的提示词和模型返回的动作计划，并逐条记录正在执行的动作；分享前请检查隐私。关闭不会删除旧记录。")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding()
                if diskFailed {
                    Text("日志写入失败，当前记录仍可复制。请检查设备空间。").foregroundStyle(.orange)
                }
                if lines.isEmpty { empty }
                ForEach(Array(lines.reversed())) { entry in
                    row(entry)
                    Divider()
                }
            }
            .padding(.bottom, 20)
        }
        .onAppear { DiagLog.shared.flush(); reload() }
        // The log keeps growing while this is open.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 700_000_000)
                reload()
            }
        }
    }

    private var empty: some View {
        Text("还没有记录。\n说一句话、导出一次，这里就会有内容。")
            .font(.subheadline).foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 60)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("diag.empty")
    }

    private func row(_ entry: DiagLog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(entry.stamp).font(.caption2.monospacedDigit()).foregroundStyle(Theme.secondary)
                Text(entry.category).font(.caption2.weight(.semibold)).foregroundStyle(colour(entry.category))
            }
            Text(entry.message).font(.caption.monospaced()).foregroundStyle(Theme.text)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 6)
    }

    @ToolbarContentBuilder private var actions: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                UIPasteboard.general.string = DiagLog.shared.text
                copied = true
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
            }
            .accessibilityLabel("复制").accessibilityIdentifier("diag.copy")
            ShareLink(item: DiagLog.shared.fileURL) { Image(systemName: "square.and.arrow.up") }
                .disabled(diskFailed)
                .accessibilityLabel("分享").accessibilityIdentifier("diag.share")
            Button(role: .destructive) {
                DiagLog.shared.clear()
                reload()
            } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel("清空").accessibilityIdentifier("diag.clear")
        }
    }

    private func reload() {
        diskFailed = DiagLog.shared.writeFailed
        let now = DiagLog.shared.lines
        if now.map(\.id) != lines.map(\.id) { lines = now }
    }

    private func colour(_ category: String) -> Color {
        if category.hasPrefix("错误") { return Theme.red }
        if category == "执行" || category == "回复" { return Theme.green }
        return Theme.accent
    }
}
