import SwiftUI
import UIKit

/// A draft is private to this sheet. Preview uses a private, serial Metal worker;
/// the live drawing canvas intentionally stays sharp for point/weight editing.
struct FilmExposureControl: View {
    @EnvironmentObject private var vm: AppModel
    @State private var open = false

    var body: some View {
        Button {
            vm.pause()
            open = true
        } label: {
            HStack {
                Label("运动快门与胶片颗粒", systemImage: "camera.filters")
                Spacer()
                if let r = vm.project.camera.exposure, r.active {
                    Text(String(format: "%.0f° · %.0f%%", r.angle, r.grain * 100)).monospacedDigit()
                } else {
                    Text("关闭")
                }
                Image(systemName: "chevron.right")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("film.exposure.open")
        .sheet(isPresented: $open) {
            FilmExposureSheet(project: vm.project)
                .environmentObject(vm)
        }
    }
}

private struct FilmExposureSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: FilmExposure
    @State private var original = false
    @State private var image: UIImage?
    @State private var failed = false
    @State private var painter = PerformancePainter()
    @State private var issue: String?

    @State private var held: Set<UUID>
    private let savedHeld: Set<UUID>
    private struct PreviewKey: Hashable {
        var recipe: FilmExposure?
        var held: Set<UUID>
    }

    init(project: Project) {
        let ids = FilmExposure.heldIDs(in: project)
        savedHeld = ids
        _held = State(initialValue: ids)
        _draft = State(initialValue: project.camera.exposure ?? FilmExposure(angle: 0, grain: 0))
    }

    private var effective: FilmExposure? { original || !draft.active ? nil : draft }
    private var changed: Bool { held != savedHeld || (draft.active ? draft : nil) != vm.project.camera.exposure }

    var body: some View {
        NavigationStack {
            Form {
                preview
                shutter
                layers
                texture
                Section {
                    Button("恢复 180° 电影预设") { draft = FilmExposure(); original = false }
                        .accessibilityIdentifier("film.exposure.preset")
                    Button("移除快门与颗粒", role: .destructive) {
                        draft = FilmExposure(angle: 0, grain: 0)
                        original = false
                    }.disabled(!draft.active)
                    if let issue { Text(issue).foregroundStyle(.red) }
                } footer: {
                    Text("整片应用，不改变原始关键帧。视频、动图和位图序列烘焙效果；编辑画布、网页、分层 PSD 和交换文件不烘焙。开启后不支持独立 SVG。")
                }
            }
            .navigationTitle("快门与颗粒")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        do {
                            try vm.setFilmExposure(angle: draft.angle, samples: draft.samples,
                                                   grain: draft.grain, seed: draft.seed, phase: draft.phase,
                                                   profile: draft.profile, readout: draft.readout, heldLayers: held)
                            dismiss()
                        } catch { issue = error.localizedDescription }
                    }
                    .disabled(!changed)
                    .accessibilityIdentifier("film.exposure.apply")
                }
            }
            .onChange(of: vm.documentEpoch) { _, _ in dismiss() }
            .onChange(of: vm.revision) { _, _ in dismiss() }
        }
    }

    private var preview: some View {
        Section {
            Picker("预览", selection: $original) {
                Text("原帧").tag(true)
                Text("成片").tag(false)
            }.pickerStyle(.segmented)
            ZStack {
                Color.black.opacity(0.85)
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .accessibilityLabel("快门预览").accessibilityIdentifier("film.exposure.frame")
                } else if failed {
                    Text("此帧无法预览，请检查素材或设备。").font(.caption).foregroundStyle(.white)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(height: 184)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .task(id: PreviewKey(recipe: effective, held: held)) {
                image = nil; failed = false
                do { try await Task.sleep(nanoseconds: 260_000_000) } catch { return }
                guard !Task.isCancelled else { return }
                var shot = vm.project
                do {
                    try FilmExposure.setHeld(held, in: &shot)
                    if let effective { try effective.apply(to:&shot) }
                    else { shot.camera.exposure = nil }
                } catch { failed = true; return }
                let bytes = await painter.frame(shot, at: vm.currentTime)
                guard !Task.isCancelled else { return }
                image = bytes.flatMap { UIImage(data: $0) }
                failed = image == nil
            }
        } footer: {
            Text(String(format: "播放头 %.3f 秒 · 最长边 512 像素预览。切镜处可放置「切镜」标记，避免前后镜头串帧。", vm.currentTime))
        }
    }

    private var shutter: some View {
        Section {
            Picker("快门曲线",selection:$draft.profile) {
                Text("均匀").tag(nil as FilmExposure.Profile?)
                Text("三角").tag(FilmExposure.Profile.triangle as FilmExposure.Profile?)
                Text("正弦").tag(FilmExposure.Profile.sine as FilmExposure.Profile?)
            }
            LabeledContent("角度", value: String(format: "%.1f°", draft.angle))
            Slider(value: $draft.angle, in: 0...360, step: 0.5)
                .accessibilityIdentifier("film.exposure.angle").accessibilityLabel("快门角度")
                .onChange(of: draft.angle) { _, angle in
                    if angle == 0 { draft.readout = nil; draft.profile = nil }
                }
            HStack {
                ForEach([0, 90, 180, 270, 360], id: \.self) { angle in
                    Button(angle == 0 ? "关闭" : "\(angle)°") {
                        draft.angle = Double(angle)
                        original = false
                    }.buttonStyle(.bordered).controlSize(.small)
                }
            }
            if draft.angle > 0 {
                Stepper("每帧采样 \(draft.samples) 次", value: $draft.samples, in: 2...16)
                    .accessibilityIdentifier("film.exposure.samples")
                LabeledContent("曝光中心偏移", value: String(format: "%+.2f 帧", draft.phase))
                Slider(value: $draft.phase, in: -0.5...0.5, step: 0.01)
                    .accessibilityIdentifier("film.exposure.phase").accessibilityLabel("曝光中心偏移")
                LabeledContent("传感器扫描", value: draft.scanTitle)
                Slider(value: Binding(get: { draft.readout ?? 0 }, set: {
                    let v = ($0 * 100).rounded() / 100
                    draft.readout = v == 0 ? nil : v
                }), in: -1...1, step: 0.01)
                    .accessibilityIdentifier("film.exposure.scan").accessibilityLabel("扫描方向和时长")
                Button("恢复全局快门") { draft.readout = nil }.disabled(draft.readout == nil)
            }
        } header: {
            Text("运动模糊")
        } footer: {
            if draft.angle > 0 {
                Text(String(format: "按工程 %@ fps，每行曝光 %.2f 毫秒。向左为自下而上，向右为自上而下。扫描和增加采样会延长渲染时间。",
                            vm.project.frameClock.label, 1000 * draft.angle / (360 * max(1,vm.project.frameRate))))
            } else {
                Text("角度为零时，保留单个时间点，可单独使用颗粒。")
            }
        }
    }

    private var layers: some View {
        Section {
            DisclosureGroup("固定本帧（\(held.count) 层）") {
                ForEach(FilmExposure.editableLayers(in: vm.project)) { layer in
                    Toggle(layer.name, isOn: Binding(get: { held.contains(layer.id) }, set: { value in
                        if value { held.insert(layer.id) } else { held.remove(layer.id) }
                    }))
                    .accessibilityIdentifier("film.exposure.hold." + layer.id.uuidString)
                }
            }
        } header: {
            Text("图层快门")
        } footer: {
            Text("选中后，图层自身的变换、透明度、换画与粒子固定在输出帧。父层、相机、骨骼和点形变仍参与运动模糊。全局关闭时保留此选择。")
        }
    }

    private var texture: some View {
        Section {
            LabeledContent("强度", value: String(format: "%.0f%%", draft.grain * 100))
            Slider(value: $draft.grain, in: 0...1, step: 0.01)
                .accessibilityIdentifier("film.exposure.grain").accessibilityLabel("颗粒强度")
            HStack {
                Text("种子 \(String(draft.seed))").font(.body.monospacedDigit())
                Spacer()
                Button("换一组") {
                    draft.seed = Int.random(in: 0...2_147_483_647)
                    original = false
                }.buttonStyle(.bordered).disabled(draft.grain <= 0)
            }
        } header: {
            Text("胶片颗粒")
        } footer: {
            Text("不改变透明度。相同种子、帧号和尺寸可重复生成相同纹理。")
        }
    }
}
