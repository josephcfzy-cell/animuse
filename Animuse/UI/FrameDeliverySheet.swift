import SwiftUI

/// An AI request only seeds this same editable form. The review shows the
/// actual frame numbers, not a silently clamped substitute, before writing.
struct FrameDeliverySheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var recipe: FrameDeliveryRecipe
    @State private var useRange: Bool
    @State private var first: String
    @State private var last: String
    @State private var comp: UUID?
    @State private var exportID: UUID?
    @State private var issue: String?
    private let invalidSeed: Bool

    private let source: StudioHandoff?

    init(request: StudioFrames? = nil, source: StudioHandoff? = nil) {
        let seed = request?.recipe
        self.source = source
        invalidSeed = request != nil && seed == nil
        var value = seed ?? FrameDeliveryRecipe()
        // The editable range fields own their values. Turning the range toggle
        // off must not leave the proposed frame numbers hidden in the recipe.
        value.from = nil; value.through = nil
        _recipe = State(initialValue: value)
        _useRange = State(initialValue: seed?.from != nil)
        _first = State(initialValue: seed?.from.map(String.init) ?? "0")
        _last = State(initialValue: seed?.through.map(String.init) ?? "")
    }

    private var current: Bool {
        guard let source else { return true }
        return vm.pendingStudioHandoff?.id == source.id &&
            source.matches(epoch: vm.documentEpoch, revision: vm.revision)
    }

    private var busy: Bool {
        vm.exportTask != nil || vm.renderQueue.isRunning || vm.isRecording || vm.filmInstallationInProgress
    }

    private var selection: Result<FrameDeliveryRecipe, Error> {
        Result {
            guard !invalidSeed else { throw FrameDeliveryProblem.format }
            guard current else { throw ExportError.setupFailed("工程已更改，请取消后重新发送。") }
            var value = recipe
            if value.format == .svg { value.scale = 1 }
            if useRange {
                guard let start = Int(first), let end = Int(value.sequence ? last : first) else {
                    throw FrameDeliveryProblem.range
                }
                value.from = start
                value.through = end
            }
            _ = try value.plan(project: vm.project, playhead: vm.currentTime)
            return value
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                settings.disabled(busy)
                rangeSection.disabled(busy)
                confirmSection
            }
            .navigationTitle("单帧与图像序列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .onChange(of: vm.documentEpoch) { _, _ in dismiss() }
        }
    }

    private var settings: some View {
        Section {
            Picker("格式", selection: Binding(get: { recipe.format }, set: { kind in
                if recipe.format != kind { recipe.profile = .standard }
                if kind != .svg { recipe.requirePerspective = false }
                recipe.format = kind
            })) {
                ForEach(FrameFormat.allCases) { kind in Text(kind.label).tag(kind) }
            }
            .accessibilityIdentifier("frames.format")
            if recipe.format == .tiff || recipe.format == .tga || recipe.format == .bmp {
                Picker("编码", selection: $recipe.profile) {
                    ForEach(FrameProfile.allCases.filter { $0.supports(recipe.format) }) { profile in
                        Text(profile.label).tag(profile)
                    }
                }.accessibilityIdentifier("frames.profile")
            }
            if recipe.format == .jpg {
                Stepper("JPEG 质量 \(recipe.quality)", value: $recipe.quality, in: 1...100)
                    .accessibilityIdentifier("frames.quality")
            }
            if recipe.format != .svg {
                Picker("尺寸", selection: $recipe.scale) {
                    Text("50%").tag(0.5); Text("75%").tag(0.75); Text("100%").tag(1.0)
                }.pickerStyle(.segmented)
            }
            if !vm.project.layerCompList.isEmpty {
                Toggle("全部组合分目录", isOn: $recipe.split)
                    .accessibilityIdentifier("frames.split")
                if !recipe.split {
                    Picker("图层组合", selection: $comp) {
                        Text("当前显隐").tag(UUID?.none)
                        ForEach(vm.project.layerCompList) { item in Text(item.name).tag(Optional(item.id)) }
                    }
                }
            }
            if !recipe.split {
                Toggle("去除画布底色与渐变", isOn: $recipe.transparent)
                    .accessibilityIdentifier("frames.transparent")
            } else {
                Text("每个组合都将去除画布底色与渐变，不改变工程。").font(.footnote)
            }
        } footer: {
            Text(recipe.profile.detail(for: recipe.format))
        }
    }

    private var rangeSection: some View {
        Section {
            Picker("类型", selection: $recipe.sequence) {
                Text("单帧").tag(false); Text("逐帧序列").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("frames.sequence")
            Toggle(recipe.sequence ? "指定范围" : "指定帧号", isOn: $useRange)
                .accessibilityIdentifier("frames.range")
            if useRange {
                LabeledContent(recipe.sequence ? "首帧" : "帧号") {
                    TextField("0", text: $first).multilineTextAlignment(.trailing)
                        .keyboardType(.numberPad).accessibilityIdentifier("frames.first")
                }
                if recipe.sequence {
                    LabeledContent("末帧") {
                        TextField("包含末帧", text: $last).multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad).accessibilityIdentifier("frames.last")
                    }
                }
            }
        } footer: {
            if let total = try? FrameDeliveryRecipe.frameCount(vm.project) {
                Text("项目帧号 0…\(total - 1)，包含首尾。未指定时取播放头所在帧或全片。")
            }
        }
    }

    @ViewBuilder private var confirmSection: some View {
        Section {
            switch selection {
            case .failure(let problem):
                Text(problem.localizedDescription).foregroundStyle(.red)
            case .success(let value):
                if let plan = try? value.plan(project: vm.project, playhead: vm.currentTime) {
                    let span = plan.range.count == 1 ? "\(plan.range.lowerBound)" : "\(plan.range.lowerBound)…\(plan.range.upperBound - 1)"
                    LabeledContent("帧号", value: span)
                    Text("\(plan.width) × \(plan.height) · \(vm.project.frameClock.label) fps · 共 \(plan.count) 张 \(value.format.label)")
                        .font(.subheadline.monospacedDigit())
                    if value.profile != .standard { LabeledContent("编码", value: value.profile.label) }
                    if value.format == .jpg { LabeledContent("JPEG 质量", value: String(value.quality)) }
                    if plan.fileExtension == "zip" {
                        Text("保留原帧号，打包 ZIP（小于 4 GiB）。仅在本机生成，不含音轨。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("确认并导出") {
                        do {
                            guard current else { throw ExportError.setupFailed("工程已更改，请取消后重新发送。") }
                            issue = nil
                            exportID = try vm.startFrameDelivery(value, layerCompID: value.split ? nil : comp)
                        } catch { issue = error.localizedDescription }
                    }.accessibilityIdentifier("frames.confirm").disabled(busy)
                }
            }
            if let issue { Text(issue).foregroundStyle(.red) }
            if let exportID, vm.exportEpoch == exportID {
                if let p = vm.exportProgress {
                    ProgressView(value: p)
                    Button("取消导出", role: .destructive) { vm.cancelExport() }
                }
                if let message = vm.exportMessage { Text(message).font(.footnote) }
                if let url = vm.exportResult {
                    ShareLink(item: url) { Label("分享或存储到文件", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("frames.share")
                }
            }
        }
    }
}
