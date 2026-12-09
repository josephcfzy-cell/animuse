import SwiftUI

struct AIPanel: View {
    @EnvironmentObject var vm: AppModel
    @State private var prompt = ""

    private struct Quick: Identifiable { let label: String; let preset: String; let hint: String; var id: String { label } }
    private let quick: [Quick] = [
        Quick(label: "挥手", preset: "wave", hint: ""), Quick(label: "点头", preset: "nod", hint: ""), Quick(label: "摇头", preset: "shake", hint: ""), Quick(label: "跳", preset: "jump", hint: ""), Quick(label: "走路", preset: "walk", hint: ""), Quick(label: "跑", preset: "run", hint: ""), Quick(label: "跳舞", preset: "dance", hint: ""), Quick(label: "转圈", preset: "spin", hint: ""), Quick(label: "拍手", preset: "clap", hint: ""), Quick(label: "弹跳", preset: "bounce", hint: ""), Quick(label: "说话", preset: "talk", hint: ""), Quick(label: "眨眼", preset: "blink", hint: ""), Quick(label: "看左", preset: "look", hint: "left"), Quick(label: "看右", preset: "look", hint: "right"), Quick(label: "惊讶", preset: "surprise", hint: ""), Quick(label: "呼吸", preset: "breathe", hint: ""), Quick(label: "尾巴", preset: "tailwag", hint: ""), Quick(label: "入场", preset: "enter", hint: ""), Quick(label: "笑", preset: "expression", hint: "happy"), Quick(label: "难过", preset: "expression", hint: "sad"), Quick(label: "惊讶", preset: "expression", hint: "surprised"), Quick(label: "耸肩", preset: "shrug", hint: ""), Quick(label: "踢腿", preset: "kick", hint: ""), Quick(label: "出拳", preset: "punch", hint: ""), Quick(label: "蹲下", preset: "sit", hint: ""), Quick(label: "张望", preset: "look_around", hint: ""), Quick(label: "打喷嚏", preset: "sneeze", hint: ""), Quick(label: "鞠躬", preset: "bow", hint: "")
    ]
    private let examples = ["挥挥手然后跳两下，再笑一下", "一边走一边说话", "耸耸肩，踢一脚，然后鞠躬", "把 0 到 2 秒加快 2 倍", "修一下身体权重并左右镜像", "给右前臂加个 IK 手柄", "下雪，给角色加发光，镜头推近", "把云朵设成正片叠底", "对 photo 去背景", "保存为动作 greet", "用动作 greet", "循环 3 遍"]
    @State private var actionName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Picker("模型", selection: $vm.plannerKind) {
                        if OnDevicePlannerSupport.available {
                            Text(PlannerKind.onDevice.title).tag(PlannerKind.onDevice)
                        }
                        Text(PlannerKind.cloud.title).tag(PlannerKind.cloud)
                        Text(PlannerKind.builtin.title).tag(PlannerKind.builtin)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: vm.plannerKind) { _, _ in vm.savePlannerSettings() }
                    Button(role: .destructive) {
                        vm.clearAnimation()
                    } label: {
                        Image(systemName: "trash").frame(width: 36, height: 36)
                    }
                    .disabled(!vm.project.bones.contains { !$0.anim.isEmpty } && !vm.project.layers.contains { !$0.anim.isEmpty })
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 9))
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("描述动画，例如：挥挥手然后跳两下", text: $prompt, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await vm.runPlanner(prompt: prompt) } }
                    Button {
                        Task { await vm.runPlanner(prompt: prompt) }
                    } label: {
                        HStack(spacing: 6) {
                            if vm.isPlanning { ProgressView().tint(.black) } else { Image(systemName: "sparkles") }
                            Text("生成")
                        }
                        .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.isPlanning || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Label2(text: "快速动作（从当前时间开始）")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quick) { item in
                            Chip(text: item.label) { vm.applyPreset(item.preset, hint: item.hint) }
                        }
                    }
                }
                Label2(text: "试试这些提示词")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(examples, id: \.self) { e in
                            Button { prompt = e } label: {
                                Text(e).font(.caption).foregroundStyle(Theme.blue)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Theme.card, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if vm.plannerKind == .cloud {
                    cloudSettings
                }
                if vm.plannerKind == .onDevice {
                    Label2(text: "端侧模型在本机运行（iOS 26+），不联网、不计费。")
                }
                if let report = vm.lastReport {
                    reportView(report)
                }
                actionLibrary
            }
            .padding(12)
        }
    }

    private var actionLibrary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label2(text: "动作库（保存整段关键帧，随时复用）")
            HStack(spacing: 8) {
                TextField("动作名，如 greet", text: $actionName).textFieldStyle(.roundedBorder)
                Button { vm.saveAction(named: actionName.isEmpty ? "action" : actionName) } label: { Label("保存", systemImage: "square.and.arrow.down") }
                    .buttonStyle(.bordered).font(.caption)
            }
            if vm.project.actionList.isEmpty {
                Label2(text: "还没有动作。AI 也可以说「保存为动作 greet」「用动作 greet」「循环 3 遍」。")
            } else {
                ForEach(vm.project.actionList) { clip in
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.stack").foregroundStyle(Theme.blue)
                        Text(clip.name).font(.caption)
                        Text(String(format: "%.1fs", clip.duration)).font(.caption2).foregroundStyle(Theme.secondary)
                        Spacer()
                        Button("在当前时间应用") { vm.applyAction(named: clip.name) }.font(.caption2).buttonStyle(.bordered)
                        Button(role: .destructive) { vm.deleteAction(named: clip.name) } label: { Image(systemName: "trash") }.buttonStyle(.bordered)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card))
                }
            }
        }
    }

    private var cloudSettings: some View {
        DisclosureGroup("云端模型设置 (OpenAI 兼容)") {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Base URL", text: $vm.cloudBaseURL).textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                TextField("模型名", text: $vm.cloudModel).textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("API Key", text: $vm.cloudAPIKey).textFieldStyle(.roundedBorder)
                HStack(spacing: 8) {
                    Button { if let s = UIPasteboard.general.string, s.count > 10 { vm.cloudAPIKey = s.trimmingCharacters(in: .whitespacesAndNewlines); vm.savePlannerSettings() } } label: { Label("从剪贴板读取 Key", systemImage: "doc.on.clipboard") }
                        .font(.caption).buttonStyle(.bordered)
                    Text("GLM Coding Plan：地址 open.bigmodel.cn/api/coding/paas/v4，模型 glm-5.3-flash").font(.caption2).foregroundStyle(Theme.secondary).lineLimit(2)
                }
                Label2(text: "Key 保存在钥匙串，只发送到你填写的地址。不填也能用「内置指令」离线生成。")
            }
            .padding(.top, 6)
            .onChange(of: vm.cloudBaseURL) { _, _ in vm.savePlannerSettings() }
            .onChange(of: vm.cloudModel) { _, _ in vm.savePlannerSettings() }
            .onChange(of: vm.cloudAPIKey) { _, _ in vm.savePlannerSettings() }
        }
        .tint(Theme.accent)
    }

    private func reportView(_ report: ApplyReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label2(text: "上次生成")
                Spacer()
                Text(report.summary).font(.caption).foregroundStyle(Theme.green)
            }
            ForEach(report.items) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.isOK ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(item.isOK ? Theme.green : Theme.red)
                    Text("\(item.action.preset)\(item.action.text.isEmpty ? "" : " · \(item.action.text)")\(item.action.shape.isEmpty ? "" : " [\(item.action.shape)]")")
                        .font(.caption).foregroundStyle(Theme.text).lineLimit(1)
                    if !item.action.target.isEmpty {
                        Text("→ \(item.action.target)").font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    Spacer()
                    if item.status != "ok" {
                        Text(item.status).font(.caption2).foregroundStyle(item.isOK ? Theme.secondary : Theme.red).lineLimit(1)
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
    }
}
