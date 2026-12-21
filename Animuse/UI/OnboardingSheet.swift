import SwiftUI

/// First-launch tour: compact overview of the conversation workflow.
struct OnboardingSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let onFinish: () -> Void
    @State private var page = 0

    private struct Card { var icon: String; var title: String; var text: String; var action: String? }

    private let cards: [Card] = [
        Card(icon: "sparkles", title: "一句话做短片", text: "说出角色、场景和故事。对话里能看制作进度，画布会显示做好的内容。", action: "做一段 6 秒的原创动画短片：雨夜里旅人走进车站"),
        Card(icon: "paperclip", title: "素材发到对话里", text: "用输入框旁的附件按钮加入参考图、视频或文件，再说想怎么用。", action: nil),
        Card(icon: "slider.horizontal.3", title: "需要时再打开工具", text: "直接说要改什么；想手动调骨骼、画笔或关键帧时，再从工具里打开对应面板。", action: nil),
    ]

    var body: some View {
        VStack(spacing: 18) {
            TabView(selection: $page) {
                ForEach(cards.indices, id: \.self) { i in
                    VStack(spacing: 14) {
                        Spacer()
                        Image(systemName: cards[i].icon).font(.system(size: 56)).foregroundStyle(Theme.accent)
                        Text(cards[i].title).font(.title2.weight(.semibold))
                        Text(cards[i].text).font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).padding(.horizontal, 32)
                        if let a = cards[i].action {
                            Button {
                                onFinish()
                                dismiss()
                                vm.chatDraft = a
                            } label: { Label("把示例放进输入框", systemImage: "text.cursor") }
                                .buttonStyle(.borderedProminent).controlSize(.regular)
                        }
                        Spacer()
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page)
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            Button(page < cards.count - 1 ? "下一页" : "开始使用") {
                if page < cards.count - 1 { withAnimation { page += 1 } } else { onFinish(); dismiss() }
            }
            .buttonStyle(.borderedProminent)
            .padding(.bottom, 30)
        }
        .background(Theme.background.ignoresSafeArea())
        .animuseAppearance()
    }
}
