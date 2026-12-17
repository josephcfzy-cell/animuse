import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Keep draft data and the thumbnail renderer outside the user's active project.
/// Only an explicit "创建新工程" passes a validated snapshot to the installer.
@MainActor
struct ShortFilmSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var editing: Bool

    @State private var director:DirectorRequest?
    @State private var filmTrace = ProductionTrace()
    @State private var brief = ""
    @State private var seconds = 20.0
    @State private var customDuration = false
    @State private var format = "portrait"
    @State private var continuity = "auto"
    @State private var offline = false
    @State private var privacy = DirectorDraftPrivacy()
    private var localTemplate: Bool { offline || privacy.locked }
    @State private var external = false
    @State private var importedJSON = ""
    @State private var copied = false

    @State private var draft: ShortFilmDraft?
    @State private var sourceName = ""
    @State private var reviewing = false
    @State private var selectedShot = 0
    @State private var jumpToShot = UUID()
    @State private var narrate = false
    @State private var useMiMo = false
    @State private var showMiMoSettings = false
    @State private var miMoApproval: MiMoFilmApproval?
    @State private var score = false
    @State private var directExport = false
    @State private var copiedDraft = false
    @State private var sample = FilmSample.middle
    @State private var guides = false
    @State private var previewPaused = false
    @State private var phase: Phase?
    @State private var operation: Task<Void, Never>?
    @State private var stopping = false
    @State private var failure: String?
    @State private var discard = false
    @State private var replace = false

    @State private var stillsTask: Task<Void, Never>?
    @State private var stillsToken = UUID()
    @State private var renderedDraft: ShortFilmDraft?
    @State private var stills: [[UIImage]] = []
    @State private var stillsError = false
    @State private var frameBuilder = ShortFilmFrameBuilder()
    @State private var motionTask: Task<Void, Never>?
    @State private var motionToken = UUID()
    @State private var motionFrames: [UIImage] = []
    @State private var motionStart = Date()
    @State private var motionRate = 12.0
    @State private var motionError = false

    private enum Phase { case planning, installing }
    private var busy: Bool { phase != nil }
    private var unsaved: Bool { draft != nil || !brief.isEmpty || !importedJSON.isEmpty }
    private var readyToPlan: Bool {
        if external {
            return importedJSON.utf8.count <= ShortFilmPrompt.responseByteLimit &&
                !importedJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return (try? ShortFilmPrompt.validateBrief(brief, seconds: seconds)) != nil
    }

    private var source: String {
        if external { return "外部分镜" }
        if localTemplate || vm.plannerKind == .builtin { return "离线模板" }
        return vm.plannerKind == .onDevice ? "端侧模型" : "云端模型"
    }

    private var hasSpeech: Bool {
        draft?.shots.contains { !$0.narration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } == true
    }

    @ViewBuilder private var storyScreen: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if reviewing, let binding = Binding<ShortFilmDraft>($draft) {
                            storyboard(binding)
                        } else {
                            setup
                        }
                    }
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .disabled(busy)
                }
                .id(reviewing)
                .onChange(of: jumpToShot) { _, _ in
                    proxy.scrollTo("film.shotRail.anchor", anchor: .top)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
            .navigationTitle(reviewing ? "分镜预览" : "AI 短片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { controls }
        }
        .tint(Theme.accent)
        .animuseAppearance()
        .interactiveDismissDisabled(busy || unsaved)
    }

    @ViewBuilder private var storyInputs: some View {
        storyScreen
        .onChange(of: brief) { _, _ in copied = false }
        .onChange(of: seconds) { _, _ in copied = false }
        .onChange(of: format) { _, _ in copied = false }
        .onChange(of: continuity) { _, _ in copied = false }
        .onChange(of: hasSpeech) { _, available in if !available { narrate = false } }
        .onChange(of: narrate) { _, enabled in if !enabled { useMiMo = false; miMoApproval = nil } }
        .onChange(of: vm.miMoConfigurationVersion) { _, _ in miMoApproval = nil }
        .sheet(isPresented: $showMiMoSettings, onDismiss: resumePreview) { MiMoVoiceSettings().environmentObject(vm) }
    }

    @ViewBuilder private var storyPreview: some View {
        storyInputs
        .onChange(of: draft) { _, value in
            copiedDraft = false
            clearMotion()
            if renderedDraft != value { clearStills(); resumePreview() }
        }
        .onChange(of: selectedShot) { _, _ in clearMotion() }
        .onChange(of: sample) { _, _ in clearMotion() }
        .onChange(of: editing) { _, focused in if !focused { resumePreview() } }
        .onChange(of: reviewing) { _, visible in
            if visible { resumePreview() } else { clearMotion() }
        }
        .onChange(of: vm.documentEpoch) { _, _ in
            // The installer intentionally switches documents on success.
            if phase != .installing { stopWork(); dismiss() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { miMoApproval = nil; stopWork() }
            if phase == .active { resumePreview() }
        }
        .onDisappear { stopWork() }
    }

    var body: some View {
        storyPreview
        .sheet(item:$director) { request in
            DirectorSheet(request:request,installed:{ dismiss() }).environmentObject(vm)
        }
        .alert("无法完成操作", isPresented: Binding(get: { failure != nil },
                                              set: { if !$0 { failure = nil } })) {
            Button("好", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
        .alert("用小米 MiMo 合成旁白？", isPresented: Binding(
            get: { miMoApproval != nil }, set: { if !$0 { miMoApproval = nil } }
        ), presenting: miMoApproval) { request in
            Button(request.directExport ? "发送旁白、创建并导出" : "发送旁白并创建") { submitApproved(request) }
            Button("取消", role: .cancel) {}
        } message: { request in
            Text("音色：\(request.voice) · 最多 \(request.lineCount) 次请求。只发送非空旁白，不发送画面、工程或分镜梗概。可能消耗 API 额度；停止不能撤回已经发送的请求。不会自动重试或改用系统配音。")
        }
        .confirmationDialog("关闭后不会保留未创建的分镜和输入内容。", isPresented: $discard, titleVisibility: .visible) {
            Button("放弃并关闭", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .confirmationDialog("新分镜生成成功后会替换当前草稿。", isPresented: $replace, titleVisibility: .visible) {
            Button("重新生成分镜", role: .destructive) { generate() }
            Button("保留草稿", role: .cancel) {}
        }
    }

    @ToolbarContentBuilder
    private var controls: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("取消") {
                if busy { stopWork() }
                else if unsaved { discard = true }
                else { dismiss() }
            }
            .disabled(stopping)
            .accessibilityIdentifier("film.cancel")
        }
        if reviewing {
            ToolbarItem(placement: .primaryAction) {
                Button("改故事") {
                    editing = false
                    reviewing = false
                    if stillsTask != nil { clearStills() }
                }
                .disabled(busy)
                .accessibilityIdentifier("film.back")
            }
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("完成") { editing = false }
        }
    }

    private var actionBar: some View {
        VStack(spacing: 6) {
            if let phase {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(progressLabel(for: phase))
                        .font(.subheadline)
                    Spacer(minLength: 4)
                    Button("停止") { stopWork() }
                        .disabled(stopping)
                        .accessibilityIdentifier("film.stop")
                }
                .padding(.horizontal, 14).frame(minHeight: 48)
                .animuseGlass(cornerRadius: 24)
            } else if reviewing, let draft {
                let issue = ShortFilmInput.issue(in: draft)
                if let issue { Text(issue).font(.footnote).foregroundStyle(Theme.red) }
                HStack(spacing: 10) {
                    soundMenu
                    primary(needsMiMoKey ? "配置小米配音" : directExport ? "创建并导出" : "创建新工程", icon: needsMiMoKey ? "key" : directExport ? "square.and.arrow.up" : "plus.rectangle.on.rectangle", identifier: "film.create") {
                        if needsMiMoKey { openMiMoSettings() } else { install(draft) }
                    }
                    .disabled(issue != nil)
                }
            } else {
                primary(external ? "预览粘贴的分镜" : "生成分镜", icon: "film", identifier: "film.generate") {
                    if draft != nil { replace = true } else { generate() }
                }
                .disabled(!readyToPlan)
            }
        }
        .frame(maxWidth: 680)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }

    private func progressLabel(for phase: Phase) -> String {
        if stopping { return "正在停止…" }
        if phase == .planning { return "正在编排分镜…" }
        if narrate && useMiMo { return "正在合成小米旁白…" }
        if score && narrate { return "正在混合旁白与配乐…" }
        if score { return "正在生成配乐与环境声…" }
        return narrate ? "正在合成旁白…" : "正在创建工程…"
    }

    private func primary(_ text: String, icon: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon)
                .font(.headline)
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier(identifier)
    }

    // MARK: Story and explicit model choice

    @ViewBuilder private var setup: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("讲个故事").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Button("动画导演 · 原创角色与多角色互动") {
                director = DirectorRequest(brief:brief,seconds:min(30,max(6,Int(seconds))),localOnly:localTemplate)
            }
            Text("经典短片仅支持猫、机器人或团子。其他角色请用动画导演。")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        if draft != nil {
            Button { editing = false; reviewing = true } label: {
                Label("返回已有分镜", systemImage: "arrow.uturn.backward")
            }
            .accessibilityIdentifier("film.restore")
        }
        VStack(alignment: .leading, spacing: 10) {
            TextField("例如：雨夜里，小机器人要把迷路的星星送回天上。", text: Binding(
                get: { brief }, set: { value in
                    privacy.observe(value)
                    if privacy.locked { offline = true; useMiMo = false; miMoApproval = nil }
                    brief = value
                }), axis: .vertical)
                .lineLimit(4...10)
                .focused($editing)
                .accessibilityLabel("故事创意")
                .accessibilityIdentifier("film.brief")
            HStack {
                Button {
                    brief = "雨夜里，小机器人遇到一颗迷路的星星。它跑上屋顶，向星空挥手，送星星回家。"
                    editing = false
                } label: {
                    Label("填入示例", systemImage: "wand.and.stars").font(.subheadline)
                        .frame(minHeight: 44)
                }
                .disabled(!brief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("film.example")
                Spacer()
                counter(brief, limit: ShortFilmPrompt.briefLimit)
            }
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 4)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
        formatPicker($format, id: "film.format")
        continuityPicker($continuity, id: "film.continuity")
        VStack(alignment: .leading, spacing: 10) {
            Text("片长").font(.headline)
            let durationMode = Binding<Double>(get: { customDuration ? 0 : seconds }, set: { value in
                customDuration = value == 0
                if value != 0 { seconds = value }
            })
            Picker("片长", selection: durationMode) {
                ForEach([12, 20, 30], id: \.self) { length in Text("\(length) 秒").tag(Double(length)) }
                Text("自定").tag(0.0)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("film.duration")
            if customDuration {
                Stepper(value: $seconds, in: 10...30, step: 1) {
                    Text("\(Int(seconds)) 秒").font(.subheadline.monospacedDigit())
                }
                .accessibilityIdentifier("film.customDuration")
            }
        }
        if !external {
            VStack(alignment: .leading, spacing: 10) {
                Text("分镜来源").font(.headline)
                Picker("分镜来源", selection: $offline) {
                    Text("当前模型").tag(false)
                    Text("离线模板").tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(privacy.locked)
                .accessibilityIdentifier("film.mode")
                Text(sourceDescription).font(.footnote).foregroundStyle(.secondary)
            }
        }
        DisclosureGroup(isExpanded: $external) {
            externalInput
        } label: {
            Label("用外部大模型", systemImage: "doc.on.doc").font(.headline)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private var sourceDescription: String {
        if privacy.locked { return "已按要求锁定本次草稿仅限本机，修改故事也不会开启云端分镜或小米配音。" }
        if offline { return "按角色、场景和动作关键词套用本地故事模板，故事不会发送到模型服务。" }
        switch vm.plannerKind {
        case .builtin: return "当前使用内置指令，分镜会按离线模板编排，故事不会发送到模型服务。"
        case .onDevice: return "使用这台设备上的模型，不会把故事转发到云端。"
        case .cloud: return "点“生成分镜”会向设置中的云端模型发送故事、片长、画幅和分镜要求，不发送当前工程。也可改用离线模板。"
        }
    }

    private var externalInput: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("复制要求给你选择的模型，再粘贴完整 JSON。这里只在本机解析，按上方片长与画幅排镜。")
                .font(.footnote).foregroundStyle(.secondary)
            Button { copyInstructions() } label: {
                Label(copied ? "已复制分镜要求" : "复制分镜要求", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(minHeight: 36)
            }
            .buttonStyle(.bordered)
            .disabled((try? ShortFilmPrompt.validateBrief(brief, seconds: seconds)) == nil)
            .accessibilityIdentifier("film.copy")
            HStack {
                Text("分镜 JSON").font(.subheadline.bold())
                Spacer()
                // PasteButton requests the user's paste action. Never poll or read UIPasteboard.
                PasteButton(payloadType: String.self) { strings in
                    if let text = strings.first { importedJSON = text }
                }
                .accessibilityIdentifier("film.paste")
            }
            TextEditor(text: $importedJSON)
                .font(.footnote.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .focused($editing)
                .frame(minHeight: 120, maxHeight: 200)
                .padding(6)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("外部分镜 JSON")
                .accessibilityIdentifier("film.json")
            if importedJSON.utf8.count > ShortFilmPrompt.responseByteLimit {
                Text("内容超过 32 KB，请只保留分镜 JSON。").font(.footnote).foregroundStyle(Theme.red)
            }
        }
        .padding(.top, 12)
    }

    private func copyInstructions() {
        do {
            try privacy.check([brief],remote:true,keys:[vm.cloudAPIKey,vm.miMoAPIKey])
            let story = try ShortFilmPrompt.validateBrief(brief, seconds: seconds)
            let text = ShortFilmPrompt.externalInstructions(brief: story, requestedSeconds: seconds, format: format,
                                                            continuity: continuity == "auto" ? nil : continuity)
            UIPasteboard.general.setItems([[UTType.plainText.identifier: text]])
            copiedDraft = false
            copied = true
        } catch { failure = error.localizedDescription }
    }

    // MARK: The shot list stays local until installation

    private func formatPicker(_ mode: Binding<String>, id: String) -> some View {
        let wide = mode.wrappedValue == "cinema"
        let fps = ShortFilmDirector.frameRate(for: mode.wrappedValue)
        let size = wide ? "1920 × 1080" : "1080 × 1920"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("画幅").font(.headline)
                Spacer(minLength: 8)
                Text("\(size) · \(fps) fps")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityIdentifier(id + ".spec")
            }
            Picker("画幅", selection: mode) {
                ForEach(ShortFilmDirector.formats, id: \.self) { slug in
                    Text(ShortFilmDirector.label(for: slug)).tag(slug)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier(id)
            Text(wide ? "按场景布光，前后景随镜头移动。创建后可分层调整。" : "适合手机全屏播放。宽银幕模式可用自动布光。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func reviewFormat(_ film: Binding<ShortFilmDraft>) -> Binding<String> {
        Binding(get: { film.wrappedValue.format ?? "portrait" }, set: { mode in
            do {
                // Retime only. Switching the lens must never trim an in-progress title or narration.
                let retimed = try FilmTrim.retimed(film.wrappedValue, to: mode)
                editing = false
                film.wrappedValue = retimed
                format = mode
            } catch { failure = error.localizedDescription }
        })
    }

    private func continuityPicker(_ mode: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            choice("场景衔接", options: ShortFilmDirector.continuities, selection: mode, id: id)
            Text(mode.wrappedValue == "linked"
                 ? "相邻镜头沿用同一世界的地标和光色。"
                 : mode.wrappedValue == "independent"
                    ? "允许每镜使用独立布景，适合明确换地点的段落。"
                    : "相近的布景尽量衔接，明确换地点时保留差异。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func reviewContinuity(_ film: Binding<ShortFilmDraft>) -> Binding<String> {
        Binding(get: { film.wrappedValue.continuity ?? "auto" }, set: { mode in
            guard ShortFilmDirector.continuities.contains(mode) else { return }
            editing = false
            film.wrappedValue.continuity = mode
            continuity = mode
        })
    }

    @ViewBuilder
    private func storyboard(_ film: Binding<ShortFilmDraft>) -> some View {
        let story = film.wrappedValue
        VStack(alignment: .leading, spacing: 10) {
            Text("\(sourceName) · \(story.shots.count) 镜 · \(Int(story.duration.rounded())) 秒")
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent)
                .accessibilityAddTraits(.isHeader)
            TextField("短片标题", text: film.title)
                .font(.title2.bold())
                .focused($editing)
                .accessibilityLabel("短片标题")
                .accessibilityIdentifier("film.title")
            if !story.synopsis.isEmpty {
                Text(story.synopsis).font(.subheadline).foregroundStyle(.secondary)
            }
            formatPicker(reviewFormat(film), id: "film.reviewFormat")
            continuityPicker(reviewContinuity(film), id: "film.reviewContinuity")
            choice("主角", options: ShortFilmDirector.characters, selection: film.character, id: "film.character")
        }
        VStack(alignment: .leading, spacing: 10) {
            shotRail(story).id("film.shotRail.anchor")
            if story.shots.indices.contains(selectedShot) {
                shotPreview(story)
                trimControls(film, index: selectedShot)
                shotEditor(film.shots[selectedShot], index: selectedShot)
                    .id(selectedShot)
            }
        }
        storyPreflight(story)
        soundOptions
        if score {
            choice("声音风格", options: ShortFilmDirector.scoreStyles,
                   selection: automatic(film.scoreStyle), id: "film.scoreStyle")
            FilmScoreAudition(draft: story, shotIndex: selectedShot,
                              suspended: busy || showMiMoSettings || miMoApproval != nil || discard)
        }
        Toggle("创建后立即导出高画质 MP4", isOn: $directExport)
            .accessibilityIdentifier("film.directExport")
        if directExport {
            Text("先保存可编辑工程，再按工程帧率导出；有音轨时保留声音。不自动写入相册或对外发送。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        Button { copyStoryboard(story) } label: {
            Label(copiedDraft ? "已复制分镜 JSON" : "复制当前分镜 JSON", systemImage: copiedDraft ? "checkmark" : "doc.on.doc")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .disabled(ShortFilmInput.issue(in: story) != nil)
        .accessibilityIdentifier("film.copyDraft")
        .accessibilityHint("包含标题、故事和各镜台词，可在外部模型中继续改稿。")
    }

    private func storyPreflight(_ story: ShortFilmDraft) -> some View {
        let notes = ShortFilmPreflight.check(story, narrating: narrate)
        return DisclosureGroup("剪辑检查（\(notes.count) 条建议）") {
            VStack(alignment: .leading, spacing: 10) {
                if notes.isEmpty {
                    Text("未发现明显的分镜规则冲突。请再检查动作、画面和听感。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(notes) { note in
                    Button {
                        editing = false
                        selectedShot = note.shot
                        jumpToShot = UUID()
                    } label: {
                        Text("第 \(note.shot + 1) 镜：\(note.concern.advice)")
                            .font(.footnote).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityHint("选择对应镜头")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("film.preflight")
        .padding(14)
        .animuseGlass(cornerRadius: 18)
    }

    private var needsMiMoKey: Bool { narrate && useMiMo && hasSpeech && vm.miMoAPIKey.isEmpty }

    private func openMiMoSettings() {
        editing = false
        clearMotion()
        showMiMoSettings = true
    }

    private var providerPicker: some View {
        Picker("旁白来源", selection: $useMiMo) {
            Text("系统语音").tag(false)
            Text("小米 MiMo").tag(true)
        }
        .disabled(privacy.locked)
        .accessibilityIdentifier("film.provider")
    }

    /// The creation bar always shows what the user will hear, even when the
    /// detailed mix controls are below the currently selected shot.
    private var soundMenu: some View {
        let enabledVoice = narrate && hasSpeech
        let status = enabledVoice && useMiMo ? (score ? "小米混音" : "小米旁白")
            : (score ? (enabledVoice ? "混音" : "配乐") : (enabledVoice ? "旁白" : "无声"))
        return Menu {
            Toggle("原创配乐与环境声", isOn: $score)
            Toggle("生成旁白", isOn: $narrate).disabled(!hasSpeech)
            if enabledVoice { providerPicker.pickerStyle(.inline) }
            Button { openMiMoSettings() } label: { Label("小米配音设置", systemImage: "waveform") }
        } label: {
            Label(status, systemImage: score || enabledVoice ? "speaker.wave.2" : "speaker.slash")
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14).frame(minHeight: 46)
                .animuseGlass(cornerRadius: 23)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("声音设置")
        .accessibilityValue(status)
        .accessibilityIdentifier("film.soundOptions")
    }

    private var soundOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("声音", systemImage: "waveform").font(.headline).accessibilityAddTraits(.isHeader)
            Toggle("原创配乐与环境声", isOn: $score)
                .frame(minHeight: 44)
                .accessibilityIdentifier("film.score")
            Text("在设备上按镜头生成。旁白响起时降低配乐，合成一条音轨。")
                .font(.footnote).foregroundStyle(.secondary)
            Divider().padding(.vertical, 4)
            Toggle("生成旁白", isOn: $narrate)
                .frame(minHeight: 44)
                .disabled(!hasSpeech)
                .accessibilityIdentifier("film.narrate")
            if narrate && hasSpeech {
                providerPicker.pickerStyle(.segmented).padding(.vertical, 4)
                if useMiMo {
                    Button { openMiMoSettings() } label: {
                        HStack {
                            Label(vm.miMoAPIKey.isEmpty ? "设置小米 API Key" : "音色 · " + vm.miMoVoice,
                                  systemImage: "waveform")
                            Spacer()
                            Text("设置与试听").font(.subheadline)
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("film.mimoSettings")
                    Text("确认创建时，向小米发送非空旁白进行合成。即使使用离线分镜，也需要联网，可能消耗 API 额度。")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("使用系统语音逐镜合成，空白台词不朗读。不向小米发送文字。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Text(hasSpeech ? "可选系统语音或小米 MiMo，不需要麦克风。" : "先为至少一个镜头填写旁白。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Divider().padding(.vertical, 4)
            Label("创建后切换到独立的新工程，可继续编辑。导出 MP4 时可选“高画质编码”。", systemImage: "square.on.square")
                .font(.footnote).foregroundStyle(.secondary)
            if score || narrate {
                Label("要保留声音，请在导出面板打开“带音频”。", systemImage: "speaker.wave.2")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if vm.autoSyncCloud {
                Label("已开启 iCloud 自动同步，新工程也会按现有设置同步。", systemImage: "icloud")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func copyStoryboard(_ story: ShortFilmDraft) {
        do {
            let checked = try ShortFilmInput.validated(story, seconds: story.duration)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(checked)
            guard data.count <= ShortFilmPrompt.responseByteLimit else { throw ShortFilmPrompt.Problem.tooLarge }
            UIPasteboard.general.setItems([[UTType.plainText.identifier: String(decoding: data, as: UTF8.self)]])
            copied = false
            copiedDraft = true
        } catch { failure = error.localizedDescription }
    }

    private func shotRail(_ story: ShortFilmDraft) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(story.shots.indices, id: \.self) { i in
                    let selected = i == selectedShot
                    Button {
                        editing = false
                        selectedShot = i
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ZStack {
                                Color.black.opacity(0.7)
                                if let thumbnail = still(for: story, at: i, sample: .middle) {
                                    Image(uiImage: thumbnail).resizable().scaledToFit()
                                } else {
                                    Image(systemName: "film").foregroundStyle(.white.opacity(0.65))
                                }
                            }
                            .frame(width: 104, height: 58.5)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .accessibilityHidden(true)
                            Text("第 \(i + 1) 镜").font(.subheadline.weight(.semibold))
                            Text(rangeLabel(story, index: i)).font(.caption.monospacedDigit())
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .foregroundStyle(selected ? Color.black : Theme.text)
                        .background(selected ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityLabel("第 \(i + 1) 镜，\(story.shots[i].title)")
                    .accessibilityValue(rangeLabel(story, index: i))
                    .accessibilityIdentifier("film.shot.\(i)")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func rangeLabel(_ story: ShortFilmDraft, index: Int) -> String {
        let start = story.shots.prefix(index).reduce(0.0) { $0 + $1.duration }
        return String(format: "%.2f – %.2f 秒", start, start + story.shots[index].duration)
    }

    private func still(for story: ShortFilmDraft, at index: Int, sample: FilmSample) -> UIImage? {
        guard renderedDraft == story, stills.indices.contains(index),
              stills[index].indices.contains(sample.rawValue) else { return nil }
        return stills[index][sample.rawValue]
    }

    private func shotPreview(_ story: ShortFilmDraft) -> some View {
        let cut = FilmTrim(story, index: selectedShot)
        let image = still(for: story, at: selectedShot, sample: sample)
        let motion = motionFrames
        let ratio: CGFloat = story.format == "cinema" ? 16.0 / 9.0 : 9.0 / 16.0
        return VStack(alignment: .leading, spacing: 8) {
            // Reserve the monitor while updating so that timing controls never move under a finger.
            Color.black.aspectRatio(ratio, contentMode: .fit)
                .overlay {
                    if !motion.isEmpty {
                        FilmMovingMonitor(frames: motion, began: motionStart, rate: motionRate, guides: guides)
                        .accessibilityLabel("第 \(selectedShot + 1) 镜的无声循环预览")
                        .accessibilityIdentifier("film.motionPreview")
                    } else if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .overlay { if guides { FilmGuides() } }
                            .accessibilityLabel("第 \(selectedShot + 1) 镜的\(sample.title)")
                            .accessibilityIdentifier("film.still")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 250)
                .background(Color.black)
                .overlay { if image == nil && motionFrames.isEmpty { previewStatus(story) } }
                .clipShape(RoundedRectangle(cornerRadius: 16))
            HStack {
                Text(cut.timecode(at: sample)).font(.subheadline.monospacedDigit())
                    .accessibilityIdentifier("film.timecode")
                Text(!motionFrames.isEmpty ? "无声循环" : guides && image != nil ? "安全区 10%" : "无声静帧")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button { guides.toggle() } label: {
                    Label("构图线", systemImage: "grid").font(.subheadline)
                        .frame(minHeight: 44)
                        .foregroundStyle(guides ? Theme.accent : Theme.secondary)
                }
                .disabled(image == nil)
                .accessibilityValue(guides ? "开启" : "关闭")
                .accessibilityHint("显示三分线和安全区，不会导出。")
                .accessibilityIdentifier("film.guides")
            }
            Picker("取帧位置", selection: $sample) {
                ForEach(FilmSample.allCases, id: \.self) { moment in
                    Text(moment.title).tag(moment)
                }
            }
            .pickerStyle(.segmented)
            .disabled(image == nil)
            .accessibilityIdentifier("film.sample")
            HStack {
                Button {
                    if motionTask != nil || !motionFrames.isEmpty { clearMotion() }
                    else { playMotion(story) }
                } label: {
                    Label(motionTask != nil ? "取消加载" : motionFrames.isEmpty ? "查看动作" : "停止循环",
                          systemImage: motionTask != nil || !motionFrames.isEmpty ? "stop.circle" : "play.circle")
                        .frame(minHeight: 38)
                }
                .accessibilityIdentifier("film.motion")
                .disabled(stillsTask != nil || ShortFilmInput.issue(in: story) != nil)
                Text(motionError ? "无法预览动作，可继续使用静帧。" : "从取帧位置播放附近最多 3 秒")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func previewStatus(_ story: ShortFilmDraft) -> some View {
        VStack(spacing: 4) {
            if stillsTask != nil {
                ProgressView().controlSize(.small)
                Text("正在渲染分镜…").font(.footnote)
                Button("停止预览") { previewPaused = true; clearStills() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("film.pausePreview")
            } else {
                Text(stillsError ? "静帧暂不可用，仍可编辑文字分镜。" : previewPaused ? "静帧预览已暂停。" : "分镜已修改，可重新取帧。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button { renderEditedDraft(story) } label: {
                    Label("刷新静帧", systemImage: "arrow.clockwise")
                        .frame(minHeight: 44)
                }
                .disabled(ShortFilmInput.issue(in: story) != nil)
                .accessibilityIdentifier("film.refresh")
            }
        }
        .padding(.horizontal, 8).multilineTextAlignment(.center)
    }

    private func trimControls(_ film: Binding<ShortFilmDraft>, index: Int) -> some View {
        let cut = FilmTrim(film.wrappedValue, index: index)
        let prefix = "film.shot.\(index)"
        let position = Binding<Double>(get: {
            guard film.wrappedValue.shots.indices.contains(index) else { return Double(cut.count) }
            return Double(FilmTrim(film.wrappedValue, index: index).count)
        }, set: { value in
            guard value.isFinite, film.wrappedValue.shots.indices.contains(index) else { return }
            editing = false
            film.wrappedValue = FilmTrim.movingCut(in: film.wrappedValue, at: index, to: Int(value.rounded()))
        })
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("镜头时长", systemImage: "scissors").font(.subheadline.weight(.semibold))
                Spacer()
                Text(cut.durationLabel).font(.footnote.monospacedDigit())
                    .accessibilityIdentifier(prefix + ".length")
            }
            HStack(spacing: 8) {
                Button { position.wrappedValue -= 1 } label: {
                    Image(systemName: "minus").frame(width: 44, height: 44)
                }
                .disabled(cut.count <= cut.minimum)
                .accessibilityLabel("缩短一帧")
                .accessibilityIdentifier(prefix + ".shorter")
                if cut.maximum > cut.minimum {
                    Slider(value: position, in: Double(cut.minimum)...Double(cut.maximum), step: 1)
                        .accessibilityLabel("调整第 \(index + 1) 镜时长")
                        .accessibilityValue(cut.durationLabel)
                        .accessibilityIdentifier(prefix + ".trim")
                } else {
                    Text("两镜均已最短").font(.footnote).frame(maxWidth: .infinity)
                }
                Button { position.wrappedValue += 1 } label: {
                    Image(systemName: "plus").frame(width: 44, height: 44)
                }
                .disabled(cut.count >= cut.maximum)
                .accessibilityLabel("延长一帧")
                .accessibilityIdentifier(prefix + ".longer")
            }
            Text("与第 \(cut.adjacent + 1) 镜共用切点，整片时长不变。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .animuseGlass(cornerRadius: 18)
        .id(prefix)
    }

    private func shotEditor(_ shot: Binding<ShortFilmShot>, index: Int) -> some View {
        let prefix = "film.shot.\(index)"
        return VStack(alignment: .leading, spacing: 10) {
            editableLine("镜头标题", text: shot.title, limit: ShortFilmDirector.shotTitleLimit, id: prefix + ".title")
            VStack(spacing: 0) {
                choice("场景", options: ShortFilmDirector.looks, selection: shot.look, id: prefix + ".look")
                choice("动作", options: ShortFilmDirector.motions, selection: shot.motion, id: prefix + ".motion")
                choice("运镜", options: ShortFilmDirector.cameras, selection: shot.camera, id: prefix + ".camera")
                choice("景别", options: ShortFilmDirector.framings, selection: automatic(shot.framing), id: prefix + ".framing")
                choice("主角站位", options: ShortFilmDirector.blockings, selection: automatic(shot.blocking), id: prefix + ".blocking")
                choice("角色角度", options: ShortFilmDirector.characterViews, selection: automatic(shot.characterView), id: prefix + ".characterView")
                Text("自动：走路和跑步时，角色会转为侧身。").font(.caption).foregroundStyle(.secondary)
                choice("表演节拍", options: ShortFilmDirector.actings,
                       selection: optionalChoice(shot.acting, fallback: "none"), id: prefix + ".acting")
                if (shot.acting.wrappedValue ?? "none") != "none" {
                    choice("表演时机", options: ShortFilmDirector.actingTimings,
                           selection: optionalChoice(shot.actingTiming, fallback: "middle"), id: prefix + ".actingTiming")
                }
            }
            Divider()
            editableLine("字幕", text: shot.subtitle, limit: ShortFilmDirector.subtitleLimit, id: prefix + ".subtitle")
            editableLine("旁白", text: shot.narration, limit: ShortFilmDirector.narrationLimit, id: prefix + ".narration")
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func automatic(_ slug: Binding<String?>) -> Binding<String> {
        optionalChoice(slug, fallback: "auto")
    }

    private func optionalChoice(_ slug: Binding<String?>, fallback: String) -> Binding<String> {
        Binding(get: { slug.wrappedValue ?? fallback }, set: { slug.wrappedValue = $0 })
    }

    private func choice(_ title: String, options: [String], selection: Binding<String>, id: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.subheadline.weight(.medium))
            Spacer(minLength: 4)
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { slug in Text(ShortFilmDirector.label(for: slug)).tag(slug) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityLabel(title)
            .accessibilityIdentifier(id)
        }
        .frame(minHeight: 44)
    }

    private func editableLine(_ title: String, text: Binding<String>, limit: Int, id: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                counter(text.wrappedValue, limit: limit)
            }
            TextField(title, text: text, axis: .vertical)
                .lineLimit(1...4)
                .focused($editing)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("第 \(selectedShot + 1) 镜\(title)")
                .accessibilityIdentifier(id)
        }
    }

    private func counter(_ text: String, limit: Int) -> some View {
        let count = text.count
        return Text("\(count)/\(limit)").font(.caption.monospacedDigit())
            .foregroundStyle(count > limit ? Theme.red : Theme.secondary)
            .accessibilityLabel("已输入 \(count) 字，上限 \(limit) 字")
    }

    // MARK: Explicit actions and cancellation

    private func generate() {
        guard !busy, readyToPlan else { return }
        editing = false
        let epoch = vm.documentEpoch
        let trace = ProductionTrace()
        filmTrace = trace
        trace.begin(external ? "" : brief,route:"经典短片 · \(source) · \(seconds)s")
        if !external && (DirectorRequest.routes(brief) || DirectorRequest.legend(brief)) {
            trace.step("转入动画导演")
            director = DirectorRequest(brief:brief,seconds:min(30,max(6,Int(seconds))),localOnly:localTemplate,trace:trace)
            return
        }
        let requested = seconds
        let selectedFormat = format
        let selectedContinuity = continuity == "auto" ? nil : continuity
        let origin = source
        let useTemplate = localTemplate
        let input = brief
        let pasted = external ? importedJSON : nil
        phase = .planning
        operation = Task { @MainActor in
            defer { finishOperation() }
            do {
                try Task.checkCancellation()
                let plan: ShortFilmDraft
                if let pasted {
                    plan = try ShortFilmPrompt.parse(pasted, requestedSeconds: requested, format: selectedFormat,
                                                     continuity: selectedContinuity)
                } else {
                    let story = try ShortFilmPrompt.validateBrief(input, seconds: requested)
                    let remote = !useTemplate && vm.plannerKind == .cloud
                    try privacy.check([story],remote:remote,keys:remote ? [vm.cloudAPIKey,vm.miMoAPIKey] : [])
                    plan = try await vm.requestShortFilmDraft(brief: story, seconds: requested, offline: useTemplate,
                                                              format: selectedFormat, continuity: selectedContinuity)
                }
                try Task.checkCancellation()
                guard epoch == vm.documentEpoch else { return }
                let checked = try ShortFilmInput.validated(plan, seconds: requested)
                trace.step("经典方案 · \(checked.character) · \(checked.shots.count) 镜")
                if !external && DirectorRequest.conflict(checked.character,with:input) {
                    trace.step("未指定该模板，暂停替代",failed:true)
                    director = DirectorRequest(brief:input,seconds:min(30,max(6,Int(requested))),localOnly:useTemplate,trace:trace)
                    return
                }
                // Replace only after success; a failed retry must not destroy edits.
                draft = checked
                sourceName = origin
                selectedShot = 0
                narrate = false
                useMiMo = false
                score = false
                directExport = false
                sample = .middle
                previewPaused = false
                reviewing = true
                renderStills(checked)
            } catch { trace.step("经典分镜失败 · \(type(of:error))",failed:true); report(error) }
        }
    }

    private func install(_ story: ShortFilmDraft) {
        guard !busy else { return }
        editing = false
        // Going back to the brief may change the proposed duration. Always
        // install the duration of the draft shown, not an unsubmitted selection.
        let checked: ShortFilmDraft
        do { checked = try ShortFilmInput.validated(story, seconds: story.duration) }
        catch { failure = error.localizedDescription; return }
        let includeVoice = narrate && hasSpeech
        let includeScore = score
        if includeVoice && useMiMo {
            guard !privacy.locked else { failure = "本次草稿仅限本机，请使用系统语音。"; return }
            if needsMiMoKey { openMiMoSettings(); return }
            let approval = MiMoFilmApproval(story: checked, score: includeScore,
                                           directExport: directExport, configuration: vm.miMoConfigurationVersion, voice: vm.miMoVoice,
                                           epoch: vm.documentEpoch, revision: vm.revision)
            guard approval.lineCount > 0 else { failure = "请先填写旁白。"; return }
            miMoApproval = approval
            return
        }
        submit(checked, includeVoice: includeVoice, includeScore: includeScore, exportAfterInstall: directExport, approval: nil)
    }

    private func isCurrent(_ approval: MiMoFilmApproval) -> Bool {
        !privacy.locked && !vm.miMoAPIKey.isEmpty && approval.matches(configuration: vm.miMoConfigurationVersion,
                                                   voice: vm.miMoVoice, epoch: vm.documentEpoch, revision: vm.revision)
    }

    private func submitApproved(_ approval: MiMoFilmApproval) {
        miMoApproval = nil
        guard !busy, reviewing, scenePhase == .active, narrate, useMiMo, hasSpeech,
              let current = draft, let checked = try? ShortFilmInput.validated(current, seconds: current.duration),
              approval.story == checked, approval.score == score, approval.directExport == directExport,
              isCurrent(approval)
        else { failure = "分镜或配音设置已更改，请重新确认。"; return }
        submit(checked, includeVoice: true, includeScore: approval.score, exportAfterInstall: approval.directExport, approval: approval)
    }

    private func submit(_ checked: ShortFilmDraft, includeVoice: Bool, includeScore: Bool,
                        exportAfterInstall: Bool, approval: MiMoFilmApproval?) {
        let epoch = vm.documentEpoch, revision = vm.revision
        let pendingPreview = stillsTask
        let pendingMotion = motionTask
        if pendingPreview != nil { clearStills() }
        clearMotion()
        phase = .installing
        operation = Task { @MainActor in
            defer { finishOperation() }
            do {
                // Drain a cancelled preview batch before allocating the full project.
                await pendingPreview?.value
                await pendingMotion?.value
                try Task.checkCancellation()
                guard vm.documentEpoch == epoch, vm.revision == revision else { throw CancellationError() }
                if let approval {
                    guard scenePhase == .active, isCurrent(approval) else { throw CancellationError() }
                }
                try await vm.installShortFilm(checked, narrate: includeVoice, score: includeScore, useMiMo: approval != nil)
                filmTrace.step("经典短片已创建 · "+checked.character)
                if exportAfterInstall, !Task.isCancelled, scenePhase == .active {
                    var options = ExportOptions()
                    options.format = .mp4
                    options.fps = vm.project.fps
                    options.includeAudio = true
                    options.highQualityMP4 = true
                    vm.startExport(options: options)
                }
                dismiss()
            } catch { report(error) }
        }
    }

    private func report(_ error: Error) {
        guard !Task.isCancelled else { return }
        failure = error is CancellationError ? "工程或设置发生变化，请检查后重试。" : error.localizedDescription
    }

    private func finishOperation() {
        phase = nil
        stopping = false
        operation = nil
    }

    private func stopWork() {
        if let operation { stopping = true; operation.cancel() }
        if stillsTask != nil { clearStills() }
        clearMotion()
    }

    private func clearMotion() {
        motionTask?.cancel()
        motionTask = nil
        motionToken = UUID()
        motionFrames = []
        motionError = false
    }

    private func playMotion(_ story: ShortFilmDraft) {
        guard !busy, stillsTask == nil, scenePhase == .active, story.shots.indices.contains(selectedShot) else { return }
        clearMotion()
        let token = motionToken, index = selectedShot, point = sample, epoch = vm.documentEpoch
        editing = false
        motionTask = Task { @MainActor in
            defer { if token == motionToken { motionTask = nil } }
            do {
                let checked = try ShortFilmInput.validated(story, seconds: story.duration)
                let window = FilmMotionWindow(cut: FilmTrim(checked, index: index), sample: point)
                let encoded = try await frameBuilder.renderMotion(checked, window: window)
                try Task.checkCancellation()
                guard token == motionToken, selectedShot == index, vm.documentEpoch == epoch, draft == story else { return }
                let decoded = encoded.compactMap { UIImage(data: $0) }
                guard decoded.count == window.frames.count, !decoded.isEmpty else { throw ExportError.renderFailed }
                motionRate = window.playbackRate
                motionStart = Date()
                motionFrames = decoded
            } catch {
                if token == motionToken, !Task.isCancelled { motionError = true }
            }
        }
    }

    private func renderEditedDraft(_ story: ShortFilmDraft) {
        do {
            _ = try ShortFilmInput.validated(story, seconds: story.duration)
            editing = false
            previewPaused = false
            renderStills(story)
        } catch { failure = error.localizedDescription }
    }

    private func resumePreview() {
        guard reviewing, !editing, !busy, !previewPaused, scenePhase == .active,
              let draft, renderedDraft != draft, ShortFilmInput.issue(in: draft) == nil else { return }
        renderStills(draft, delayed: true)
    }

    private func clearStills() {
        stillsTask?.cancel()
        stillsTask = nil
        stillsToken = UUID()
        renderedDraft = nil
        stills = []
        stillsError = false
    }

    private func renderStills(_ story: ShortFilmDraft, delayed: Bool = false) {
        clearStills()
        let token = stillsToken
        let epoch = vm.documentEpoch
        renderedDraft = story
        stillsTask = Task { @MainActor in
            defer { if token == stillsToken { stillsTask = nil } }
            do {
                if delayed { try await Task.sleep(nanoseconds: 450_000_000) }
                try Task.checkCancellation()
                let checked = try ShortFilmInput.validated(story, seconds: story.duration)
                let images = try await frameBuilder.render(checked)
                try Task.checkCancellation()
                guard token == stillsToken, vm.documentEpoch == epoch, draft == story else { return }
                let decoded = images.map { strip in strip.compactMap { UIImage(data: $0) } }
                guard decoded.count == story.shots.count,
                      decoded.allSatisfy({ $0.count == FilmSample.allCases.count }) else { throw ExportError.renderFailed }
                stills = decoded
            } catch {
                if token == stillsToken && !Task.isCancelled { stillsError = true }
            }
        }
    }
}

/// Ephemeral approval bound to exactly one validated request. Not Codable, never in a project.
private struct MiMoFilmApproval {
    let story: ShortFilmDraft
    let score: Bool
    let directExport: Bool
    let configuration: UUID
    let voice: String
    let epoch: UUID
    let revision: Int

    var lineCount: Int {
        Set(story.shots.map { $0.narration.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }).count
    }

    func matches(configuration: UUID, voice: String, epoch: UUID, revision: Int) -> Bool {
        configuration == self.configuration && voice == self.voice && epoch == self.epoch && revision == self.revision
    }
}

/// Reject user edits that normalization would silently truncate. The director
/// still owns the allowed values and exact 24/30 fps timing.
private enum ShortFilmInput {
    private struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    static func issue(in draft: ShortFilmDraft) -> String? {
        typealias Director = ShortFilmDirector
        func message(_ raw: String, name: String, limit: Int, required: Bool = false) -> String? {
            if required && raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "请填写\(name)。"
            }
            if raw.utf8.count > limit * 48 || raw.unicodeScalars.count > limit * 12 || raw.count > limit {
                return "\(name)过长，请精简到 \(limit) 字以内。"
            }
            return nil
        }
        if let problem = message(draft.title, name: "短片标题", limit: Director.titleLimit, required: true) {
            return problem
        }
        for (index, shot) in draft.shots.enumerated() {
            let name = "第 \(index + 1) 镜"
            if let problem = message(shot.title, name: name + "标题", limit: Director.shotTitleLimit, required: true)
                ?? message(shot.subtitle, name: name + "字幕", limit: Director.subtitleLimit)
                ?? message(shot.narration, name: name + "旁白", limit: Director.narrationLimit) {
                return problem
            }
        }
        return nil
    }

    static func validated(_ draft: ShortFilmDraft, seconds: Double) throws -> ShortFilmDraft {
        if let issue = issue(in: draft) { throw Failure(reason: issue) }
        return try ShortFilmPrompt.validatedDraft(draft, requestedSeconds: seconds)
    }
}

/// Composition marks belong only to the monitor, never to the project or export.
private struct FilmGuides: View {
    var body: some View {
        Canvas { context, size in
            let width = size.width, height = size.height
            var thirds = Path()
            for part in [CGFloat(1) / 3, CGFloat(2) / 3] {
                thirds.move(to: CGPoint(x: width * part, y: 0))
                thirds.addLine(to: CGPoint(x: width * part, y: height))
                thirds.move(to: CGPoint(x: 0, y: height * part))
                thirds.addLine(to: CGPoint(x: width, y: height * part))
            }
            context.stroke(thirds, with: .color(.black.opacity(0.34)), lineWidth: 1.5)
            context.stroke(thirds, with: .color(.white.opacity(0.8)), lineWidth: 0.6)
            let safe = CGRect(origin: .zero, size: size).insetBy(dx: width * 0.1, dy: height * 0.1)
            var guide = Path()
            guide.addRect(safe)
            context.stroke(guide, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private enum FilmSample: Int, CaseIterable {
    case first, middle, last
    var title: String {
        switch self {
        case .first: return "首帧"
        case .middle: return "中间帧"
        case .last: return "尾帧"
        }
    }
}

/// The sheet only receives validated storyboards (3–6 shots). Work in integer
/// frames so a repeated one-frame trim never drifts onto the following shot.
private struct FilmTrim {
    let rate: Int
    let start: Int
    let count: Int
    let adjacent: Int
    let combined: Int
    let minimum: Int
    var maximum: Int { combined - minimum }
    var durationLabel: String { String(format: "%.2f 秒 · %d 帧", Double(count) / Double(rate), count) }

    init(_ story: ShortFilmDraft, index: Int) {
        let fps = ShortFilmDirector.frameRate(for: story.format)
        let lengths = story.shots.map { Int(($0.duration * Double(fps)).rounded()) }
        let other = index + 1 < lengths.count ? index + 1 : index - 1
        rate = fps
        start = lengths.prefix(index).reduce(0, +)
        count = lengths[index]
        adjacent = other
        combined = lengths[index] + lengths[other]
        minimum = Int((ShortFilmDirector.minimumShotSeconds * Double(fps)).rounded(.up))
    }

    func frame(at sample: FilmSample) -> Int {
        switch sample {
        case .first: return start
        case .middle: return start + count / 2
        case .last: return start + count - 1
        }
    }

    func timecode(at sample: FilmSample) -> String {
        let n = frame(at: sample)
        return String(format: "%02d:%02d:%02d", n / rate / 60, n / rate % 60, n % rate)
    }

    static func movingCut(in story: ShortFilmDraft, at index: Int, to frames: Int) -> ShortFilmDraft {
        guard story.shots.count >= 2, story.shots.indices.contains(index) else { return story }
        let cut = FilmTrim(story, index: index)
        let count = min(cut.maximum, max(cut.minimum, frames))
        var result = story
        result.shots[index].duration = Double(count) / Double(cut.rate)
        result.shots[cut.adjacent].duration = Double(cut.combined - count) / Double(cut.rate)
        return result
    }

    static func retimed(_ story: ShortFilmDraft, to mode: String) throws -> ShortFilmDraft {
        var result = story
        result.format = mode
        let normalized = try ShortFilmDirector.normalize(result, requestedSeconds: story.duration)
        result.duration = normalized.duration
        for i in result.shots.indices { result.shots[i].duration = normalized.shots[i].duration }
        return result
    }
}

private struct FilmMovingMonitor: View {
    let frames: [UIImage]
    let began: Date
    let rate: Double
    let guides: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / rate)) { tick in
            if !frames.isEmpty {
                let elapsed = max(0, tick.date.timeIntervalSince(began))
                let index = Int((elapsed * rate).truncatingRemainder(dividingBy: Double(frames.count)))
                Image(uiImage: frames[index]).resizable().scaledToFit()
                    .overlay { if guides { FilmGuides() } }
            }
        }
    }
}

/// Sample exact timeline frames at half cadence, within one take and at most three seconds.
private struct FilmMotionWindow: Sendable {
    let frames: [Int]
    let projectRate: Int
    var playbackRate: Double { Double(projectRate) / 2 }

    init(cut: FilmTrim, sample: FilmSample) {
        projectRate = cut.rate
        let length = min(cut.count, cut.rate * 3)
        let center = cut.frame(at: sample)
        let start = min(cut.start + cut.count - length, max(cut.start, center - length / 2))
        frames = Array(stride(from: start, to: start + length, by: 2))
    }
}

/// Independent serial Metal previews never contend for the editor's live renderer.
/// Only bounded PNG data crosses the actor boundary.
actor ShortFilmFrameBuilder {
    func stage(_ board:DirectorBoard,brief:String,seconds:Int,sources:[DirectorStage.Source],original:Project) throws -> Project {
        try DirectorStage.compile(board,brief:brief,seconds:seconds,sources:sources,original:original)
    }

    func directorPreview(_ project:Project,times:[Double]) throws -> [Data] {
        guard (1...120).contains(times.count),let renderer = Renderer.make(),renderer.setupError == nil else { throw ExportError.noRenderer }
        return try renderShot(project,with:renderer,times:times,longEdge:480)
    }

    func render(_ draft: ShortFilmDraft) throws -> [[Data]] {
        try Task.checkCancellation()
        guard ShortFilmDirector.shotRange.contains(draft.shots.count), draft.shots.count <= 6 else {
            throw ExportError.renderFailed
        }
        let project = try ShortFilmDirector.project(from: draft)
        try Task.checkCancellation()
        guard project.canvasWidth.isFinite, project.canvasHeight.isFinite,
              project.canvasWidth >= 1, project.canvasHeight >= 1,
              let renderer = Renderer.make(), renderer.setupError == nil else { throw ExportError.noRenderer }
        var images: [[Data]] = []
        for index in draft.shots.indices {
            try Task.checkCancellation()
            let cut = FilmTrim(draft, index: index)
            let times = FilmSample.allCases.map { Double(cut.frame(at: $0)) / Double(cut.rate) }
            images.append(try renderShot(project, with: renderer, times: times, longEdge: 480))
        }
        try Task.checkCancellation()
        return images
    }

    fileprivate func renderMotion(_ draft: ShortFilmDraft, window: FilmMotionWindow) throws -> [Data] {
        try Task.checkCancellation()
        let project = try ShortFilmDirector.project(from: draft)
        guard project.fps == window.projectRate, (1...45).contains(window.frames.count),
              project.canvasWidth.isFinite, project.canvasHeight.isFinite,
              project.canvasWidth >= 1, project.canvasHeight >= 1,
              let renderer = Renderer.make(), renderer.setupError == nil else { throw ExportError.noRenderer }
        let times = window.frames.map { Double($0) / Double(window.projectRate) }
        return try renderShot(project, with: renderer, times: times, longEdge: 320)
    }

    private func renderShot(_ project: Project, with renderer: Renderer, times: [Double], longEdge: Double) throws -> [Data] {
        let scale = longEdge / max(project.canvasWidth, project.canvasHeight)
        let width = max(1, Int((project.canvasWidth * scale).rounded()))
        let height = max(1, Int((project.canvasHeight * scale).rounded()))
        let mattes = try CompositeMaskGraph.plan(project)
        if !mattes.order.isEmpty {
            renderer.prepare(project:project,streamingShotAssets:true)
        } else {
            try prepareReviewAssets(project,with:renderer,times:times)
        }
        return try times.map { t in
            try Task.checkCancellation()
            return try autoreleasepool {
                guard let pixels = renderer.renderBGRA(project: project, time: t, width: width, height: height),
                      let data = Exporter.pngData(from: pixels, width: width, height: height) else {
                    throw ExportError.renderFailed
                }
                return data
            }
        }
    }

    private func prepareReviewAssets(_ project:Project, with renderer:Renderer, times:[Double]) throws {
        // Prepare textures only for the selected samples; pose evaluation still uses the full project.
        var required = Set<UUID>()
        for t in times {
            try Task.checkCancellation()
            let pose = Pose(project: project, time: t)
            for layer in project.layers where pose.isVisible(layer) && !pose.isBlankRenderDrawing(layer) {
                required.insert(layer.id)
                for m in layer.maskStencils where pose.layerAt(m.source)?.isRenderable == true { required.insert(m.source) }
            }
        }
        var assets = project
        assets.layers.removeAll { $0.isRenderable && !required.contains($0.id) }
        renderer.prepare(project: assets)
        guard !required.isEmpty, required.allSatisfy({ renderer.cache.asset(for: $0) != nil }) else {
            throw ExportError.renderFailed
        }
    }
}
