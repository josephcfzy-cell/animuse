import SwiftUI

struct AIPanel: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var resumeFilmPlayback: UUID?
    @State private var showShortFilm = false
    @State private var showPerformance = false
    private struct PreviewConsent {
        let text:String
        let document, task, configuration:UUID
        let revision:Int
    }
    @State private var pendingPreview:PreviewConsent?

    private struct Quick: Identifiable { let label: String; let preset: String; let hint: String; var id: String { "\(preset):\(hint)" } }
    private let quick: [Quick] = [
        Quick(label: "挥手", preset: "wave", hint: ""), Quick(label: "点头", preset: "nod", hint: ""), Quick(label: "摇头", preset: "shake", hint: ""), Quick(label: "跳", preset: "jump", hint: ""), Quick(label: "走路", preset: "walk", hint: ""), Quick(label: "跑", preset: "run", hint: ""), Quick(label: "跳舞", preset: "dance", hint: ""), Quick(label: "转圈", preset: "spin", hint: ""), Quick(label: "拍手", preset: "clap", hint: ""), Quick(label: "弹跳", preset: "bounce", hint: ""), Quick(label: "说话", preset: "talk", hint: ""), Quick(label: "眨眼", preset: "blink", hint: ""), Quick(label: "看左", preset: "look", hint: "left"), Quick(label: "看右", preset: "look", hint: "right"), Quick(label: "惊讶", preset: "surprise", hint: ""), Quick(label: "呼吸", preset: "breathe", hint: ""), Quick(label: "尾巴", preset: "tailwag", hint: ""), Quick(label: "入场", preset: "enter", hint: ""), Quick(label: "笑", preset: "expression", hint: "happy"), Quick(label: "难过", preset: "expression", hint: "sad"), Quick(label: "惊讶", preset: "expression", hint: "surprised"), Quick(label: "耸肩", preset: "shrug", hint: ""), Quick(label: "踢腿", preset: "kick", hint: ""), Quick(label: "出拳", preset: "punch", hint: ""), Quick(label: "蹲下", preset: "sit", hint: ""), Quick(label: "张望", preset: "look_around", hint: ""), Quick(label: "打喷嚏", preset: "sneeze", hint: ""), Quick(label: "鞠躬", preset: "bow", hint: "")
    ]
    private let examples = ["工具清单", "检查工程", "检查动作库", "检查曝光表", "检查矢量层", "检查跟踪源", "挥挥手然后跳两下，再笑一下", "一边走一边说话", "耸耸肩，踢一脚，然后鞠躬", "把 0 到 2 秒加快 2 倍", "修一下身体权重并左右镜像", "给右前臂加个 IK 手柄", "下雪，给角色加发光，镜头推近", "把云朵设成正片叠底", "对 photo 去背景", "保存为动作 greet", "用动作 greet", "循环 3 遍"]
    @State private var actionName = ""
    @State private var showActionLinks = false
    @State private var replacingSource = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    vm.editorDirector = DirectorDraftPrivacy.manualRequest(vm.chatDraft)
                } label: {
                    Label("动画导演 · 选角、分镜、预演",systemImage:"movieclapper.fill")
                        .frame(maxWidth:.infinity,minHeight:44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.chatBusy || vm.isPlanning || vm.isRecording || vm.exportTask != nil)
                Button {
                    resumeFilmPlayback = vm.isPlaying ? vm.documentEpoch : nil
                    vm.pause()
                    showShortFilm = true
                } label: {
                    Label("AI 短片", systemImage: "film.stack")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .animuseGlass(cornerRadius: 16)
                .accessibilityIdentifier("editor.shortFilm")
                .disabled(vm.chatBusy || vm.isPlanning || vm.isRecording || vm.exportTask != nil)
                Button {
                    vm.pause()
                    showPerformance = true
                } label: {
                    Label("实时表演 · 面捕、音量与手柄", systemImage: "person.wave.2")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .animuseGlass(cornerRadius: 16)
                .accessibilityIdentifier("editor.performance")
                .disabled(vm.chatBusy || vm.isPlanning || vm.isRecording || vm.exportTask != nil)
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
                    .disabled(!vm.project.bones.contains { !$0.anim.isEmpty || $0.parentCuts != nil || ($0.ikChain.map { !$0.cuts.isEmpty || !$0.influence.isEmpty } ?? false) } &&
                              !vm.project.layers.contains { !$0.anim.isEmpty } && vm.project.actionInstanceList.isEmpty)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 9))
                }

                StudioDirectoryButton(draft:$vm.chatDraft)
                // The persistent composer is now the only place to type.
                // Keep the action planner available for explicit text-only edits.
                if !vm.chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        planDraft()
                    } label: {
                        Label("把输入框的文字作为动作指令", systemImage:"figure.walk.motion")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("editor.planDraft")
                    .disabled(vm.isPlanning || vm.chatBusy || vm.isRecording || vm.exportTask != nil)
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
                            Button { vm.chatDraft = e } label: {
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
        .sheet(isPresented: $showPerformance) { FacePerformanceSheet().environmentObject(vm) }
        .sheet(isPresented: $showActionLinks) { ActionReferencesSheet().environmentObject(vm) }
        .confirmationDialog("覆盖源动作？", isPresented: $replacingSource, titleVisibility: .visible) {
            Button("更新全部引用", role: .destructive) { vm.saveAction(named: sourceName) }
        } message: {
            Text("同名源动作将被当前整段关键帧替换。引用会立即跟随，已复制的关键帧不变。")
        }
        .confirmationDialog("将画面要求发给云端预演？", isPresented:Binding(
            get:{ pendingPreview != nil },set:{ if !$0 { pendingPreview = nil } }
        ), titleVisibility:.visible, presenting:pendingPreview) { consent in
            Button("仅预演，不导出") { runDraft(consent) }
            Button("取消",role:.cancel) {}
        } message: { _ in
            Text("独立导演不支持对白。可用对话流程发送画面要求和角色描述，可能计费。台词留在本机，不合成语音、不创建工程。")
        }
        .sheet(item:$vm.editorDirector) { DirectorSheet(request:$0).environmentObject(vm) }
        .sheet(isPresented: $showShortFilm, onDismiss: shortFilmClosed) { ShortFilmSheet().environmentObject(vm) }
    }

    private func planDraft() {
        let raw = vm.chatDraft
        let request = PreviewConsent(text:raw,document:vm.documentEpoch,task:vm.activeChatSessionID,
                                     configuration:vm.filmConfigurationID,revision:vm.revision)
        let goal = DirectorDraftPrivacy.goal(raw)
        if DirectorRequest.routes(StudioReview.request(raw).prompt) {
            if FilmAgentStory.needsSpeechPreview(goal), vm.effectivePlannerKind == .cloud,
               !DirectorDraftPrivacy.requiresLocal(raw) {
                pendingPreview = request
                return
            }
        } else if FilmAgentStory.hasVoiceRequest(goal) || FilmAgentStory.unparsedSpeech(goal) {
            vm.showToast("请把故事和台词写在一起，用「剧情成片：」在对话框预演。未发送。",error:true)
            return
        }
        runDraft(request)
    }

    private func runDraft(_ request:PreviewConsent) {
        Task { @MainActor in
            guard scenePhase == .active, request.text == vm.chatDraft, request.document == vm.documentEpoch,
                  request.revision == vm.revision, request.task == vm.activeChatSessionID,
                  request.configuration == vm.filmConfigurationID else {
                vm.showToast("草稿、工程或模型设置已变化，请重新确认。",error:true)
                return
            }
            await vm.runPlanner(prompt:request.text)
        }
    }

    private func shortFilmClosed() {
        defer { resumeFilmPlayback = nil }
        guard resumeFilmPlayback == vm.documentEpoch, scenePhase == .active, !vm.isPlaying else { return }
        vm.play()
    }

    private var sourceName: String {
        let value = actionName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "action" : value
    }

    private var actionLibrary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                vm.pause()
                showActionLinks = true
            } label: {
                HStack {
                    Label("动作库 · 引用与源编辑", systemImage: "link")
                    Spacer()
                    Text("\(vm.project.actionInstanceList.count) 个引用").font(.caption)
                    Image(systemName: "chevron.right")
                }
                .frame(minHeight: 44).padding(.horizontal, 12)
            }
            .buttonStyle(.plain).animuseGlass(cornerRadius: 16)
            .accessibilityIdentifier("editor.actionReferences")
            Label2(text: "快速保存全片关键帧 · 复制后不跟随源动作")
            HStack(spacing: 8) {
                TextField("动作名，如 greet", text: $actionName).textFieldStyle(.roundedBorder)
                Button {
                    if vm.project.actionList.contains(where: { $0.name == sourceName }) { replacingSource = true }
                    else { vm.saveAction(named: sourceName) }
                } label: { Label("保存", systemImage: "square.and.arrow.down") }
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
                        Button("复制到当前帧") { vm.applyAction(named: clip.name) }.font(.caption2).buttonStyle(.bordered)
                        Button(role: .destructive) { vm.deleteAction(named: clip.name) } label: { Image(systemName: "trash") }.buttonStyle(.bordered)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card))
                }
            }
        }
    }

    private var cloudSettings: some View {
        DisclosureGroup("云端模型设置") {
            CloudSettingsFields()
                .padding(.top, 6)
        }
        .tint(Theme.controlTint(colorScheme))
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
