import SwiftUI

/// First-launch tour: four cards with a tappable sample prompt each.
struct OnboardingSheet: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let onFinish: () -> Void
    @State private var page = 0

    private struct Card { var icon: String; var title: String; var text: String; var action: String? }

    private let cards: [Card] = [
        Card(icon: "sparkles", title: "一句话做动画", text: "在下面的输入框里说一句话，直接生成可编辑的关键帧。", action: "挥挥手然后跳两下，再笑一下"),
        Card(icon: "hand.draw", title: "想手动调？进高级模式", text: "右上角随时进出：拖骨骼、刷权重、K 帧、手绘，功能一个不少。", action: "用左手指向前方，然后握拳"),
        Card(icon: "square.and.arrow.up", title: "导出成片", text: "说「导出 GIF」或「导出视频」就行：MP4、ProRes、动图、透明 PNG 序列、分层 PSD、网页动画。", action: "加个标题「你好」"),
        Card(icon: "shippingbox", title: "工程跟着你走", text: "自动保存、多文档、工程包（含音频）、iCloud。", action: "用夜空舞台模板"),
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
                                Task { await vm.runPlanner(prompt: a) }
                            } label: { Label("试一试：\(a)", systemImage: "play.fill") }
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
        .preferredColorScheme(.dark)
    }
}
