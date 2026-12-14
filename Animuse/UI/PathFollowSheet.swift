import SwiftUI

/// Choose a specific contour, not the bounding box of a whole illustration.
/// Percentage scrubbing changes draft data only. Apply writes one undo step.
struct PathFollowSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID
    private enum Mode: String, CaseIterable { case fixed = "固定", tangent = "随切线", bend = "沿线弯曲" }

    @State private var guide: UUID?
    @State private var contour = 0
    @State private var mode: Mode = .tangent
    @State private var ease: Easing = .linear
    @State private var start = "0"
    @State private var end = "1"
    @State private var from = "0"
    @State private var to = "100"
    @State private var angle = "0"
    @State private var normal = "0"
    @State private var message = ""
    @State private var epoch: UUID?
    @State private var revision: Int?
    @State private var clearing = false
    @State private var removing: Keyframe?

    private var existing: PathFollow? { vm.project.layer(layerID)?.pathFollow }
    private var draftLayer: Layer? { guide.flatMap { vm.project.layer($0) } }
    private var guides: [Layer] {
        let linked = Set(vm.project.linkedSceneList.flatMap { $0.layers.values })
        let descendants = Set(vm.project.descendants(ofLayer: layerID))
        return vm.project.sortedLayers.filter {
            $0.id != layerID && $0.kind == .vector && $0.jointPatch == nil &&
                !linked.contains($0.id) && !descendants.contains($0.id) && $0.art?.isEmpty == false
        }
    }
    private var rail: GuidePath? {
        guard let layer = draftLayer else { return nil }
        return VectorPointPose(layer: layer, pose: vm.pose)?.guidePath(shape: contour)
    }
    private func number(_ value: String) -> Double? {
        let x = Double(value.replacingOccurrences(of: ",", with: "."))
        return x?.isFinite == true ? x : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if let target = vm.project.layer(layerID) {
                    Section(target.name + " · " + vm.frameLabel) {
                        Picker("引导图层", selection: $guide) {
                            Text("请选择").tag(nil as UUID?)
                            ForEach(guides) { l in Text(l.name).tag(Optional(l.id)) }
                        }
                        .accessibilityIdentifier("pathFollow.guide")
                        if let art = draftLayer?.art {
                            Picker("轮廓", selection: $contour) {
                                ForEach(art.shapes.indices, id: \.self) { i in Text("形状 \(i + 1)").tag(i) }
                            }
                        }
                        if let rail {
                            PathFollowChart(rail: rail, value: $from)
                            Text(rail.closed ? "闭合 · 可跨圈拖动，负值反绕。最多 100 圈。" : "开曲线 · 拖动标点设置进度，0% 到 100%。")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("需要单条连续矢量轮廓，可以隐藏引导层。").foregroundStyle(.orange)
                        }
                    }
                    configuration(target)
                    if let existing { keyEditor(existing) } else { rangeEditor }
                    if !message.isEmpty { Text(message).foregroundStyle(.orange) }
                }
            }
            .navigationTitle("沿路径运动")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .onAppear { load() }
            .onChange(of: vm.documentEpoch) { _,_ in dismiss() }
            .onChange(of: guide) { old, new in if old != nil && old != new { contour = 0 } }
            .confirmationDialog("解除跟随并恢复原有位置、角度和形状？", isPresented: $clearing) {
                Button("解除路径", role: .destructive) { commit { try $0.clearPathFollow(target: layerID) } }
            }
            .alert("删除这个进度键？", isPresented: Binding(get: { removing != nil },
                   set: { if !$0 { removing = nil } }), presenting: removing) { key in
                Button("删除", role: .destructive) { commit { try $0.removePathProgress(target: layerID, time: key.time) } }
                Button("取消", role: .cancel) {}
            }
        }
    }

    @ViewBuilder private func configuration(_ target: Layer) -> some View {
        Section {
            Picker("方向", selection: $mode) {
                Text(Mode.fixed.rawValue).tag(Mode.fixed)
                Text(Mode.tangent.rawValue).tag(Mode.tangent)
                if target.kind == .vector || target.kind == .image || target.kind == .text { Text(Mode.bend.rawValue).tag(Mode.bend) }
            }.pickerStyle(.segmented)
            if mode != .fixed { value("转向修正（°）", $angle) }
            value("侧向偏移（像素）", $normal)
            if existing != nil {
                Button("只更新路径与方向") { saveSetup() }
                    .accessibilityIdentifier("pathFollow.edit")
            }
        } footer: {
            Text("原位置键变成偏移，原旋转叠加在转向上。进度按路径长度计算，首尾键外保持进度；修改引导形状后自动跟随。")
        }
    }

    private var easing: some View {
        Picker("离开此键的缓动", selection: $ease) {
            ForEach(PathFollow.easings, id: \.self) { e in Text(e.displayName).tag(e) }
        }
    }

    private var rangeEditor: some View {
        Section("建立路径") {
            value("开始（秒）", $start); value("起始进度（%）", $from)
            value("结束（秒）", $end); value("结束进度（%）", $to)
            easing
            Button("建立实时跟随") { saveSetup() }
                .disabled(guide == nil).accessibilityIdentifier("pathFollow.create")
        }
    }

    @ViewBuilder private func keyEditor(_ f: PathFollow) -> some View {
        Section("进度键 · 与上方路径设置分开保存") {
            value("时间（秒）", $start); value("路径进度（%）", $from)
            easing
            Button("写入进度键") {
                guard let t = number(start), let x = number(from) else { message = "请输入时间和进度。"; return }
                commit { try $0.keyPathProgress(target: layerID, time: t, value: x / 100, ease: ease) }
            }.accessibilityIdentifier("pathFollow.key")
        }
        Section("点按已有键编辑") {
            ForEach(f.progress.keys) { k in
                HStack {
                    Button(String(format: "%.4g 秒 · %.4g%%", k.time, k.value * 100)) {
                        start = String(k.time); from = String(k.value * 100); ease = k.easing
                        vm.scrub(to: k.time)
                    }.buttonStyle(.borderless)
                    Spacer()
                    Button(role: .destructive) { removing = k } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).disabled(f.progress.keys.count <= 1)
                        .accessibilityLabel("删除进度键")
                }
            }
        }
        Button("解除路径", role: .destructive) { clearing = true }.accessibilityIdentifier("pathFollow.clear")
    }

    private func value(_ title: String, _ binding: Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField(title, text: binding).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
        }
    }
    private func load() {
        epoch = vm.documentEpoch; revision = vm.revision
        let first = min(vm.currentTime, max(0, vm.project.duration - 1 / max(1,vm.project.frameRate)))
        start = String(first); end = String(min(first + 2, vm.project.duration))
        if let f = existing {
            guide = f.guide; contour = f.shape
            mode = f.bend ? .bend : (f.orientation ? .tangent : .fixed)
            angle = String(f.offset); normal = String(f.normal)
            start = String(vm.currentTime)
            from = String(f.progress.value(at: vm.currentTime) * 100)
            ease = f.progress.key(at: vm.currentTime, tolerance: 1e-8)?.easing ?? .linear
        } else { guide = guides.first?.id }
    }
    private func saveSetup() {
        guard let guide, let dy = number(normal), let rotation = number(mode == .fixed ? "0" : angle)
        else { message = "请选择路径，检查角度和偏移。"; return }
        let t = vm.currentTime
        if existing != nil {
            commit { try $0.editPathFollow(target: layerID, guide: guide, shape: contour, orientation: mode != .fixed,
                                            offset: rotation, normal: dy, bend: mode == .bend, time: t) }
        } else {
            guard let a = number(start), let b = number(end), let x = number(from), let y = number(to)
            else { message = "请检查时间和进度。"; return }
            commit { try $0.setPathFollow(target: layerID, guide: guide, shape: contour, orientation: mode != .fixed,
                                           offset: rotation, normal: dy, start: a, end: b, from: x/100, to: y/100,
                                           ease: ease, bend: mode == .bend) }
        }
    }
    private func commit(_ body: (inout Project) throws -> Void) {
        guard epoch == vm.documentEpoch, revision == vm.revision else { message = "工程已变动，请关闭后重试。"; return }
        do { try vm.editPathFollow(body); dismiss() }
        catch { message = error.localizedDescription }
    }
}

private struct PathFollowChart: View {
    let rail: GuidePath
    @Binding var value: String

    var body: some View {
        let percent = Double(value.replacingOccurrences(of: ",", with: ".")) ?? 0
        let u = percent.isFinite ? min(100, max(rail.closed ? -100 : 0, min(rail.closed ? 100 : 1, percent/100))) : 0
        let box = Rect.bounding(points: rail.polyline)
        return GeometryReader { geo in
            let center = Vec2(Double(geo.size.width)/2, Double(geo.size.height)/2)
            let zoom = max(0.0001, min((2*center.x - 28)/max(1,box.width), (2*center.y - 28)/max(1,box.height)))
            Canvas { context, _ in
                func point(_ p: Vec2) -> CGPoint {
                    let v = center + (p - box.center) * zoom
                    return CGPoint(x: v.x, y: v.y)
                }
                var line = Path()
                line.addLines(rail.polyline.map(point))
                context.stroke(line, with: .color(.secondary), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                let bead = point(rail.along(u * rail.total).position)
                context.fill(Path(ellipseIn: CGRect(x: bead.x-7, y: bead.y-7, width: 14, height: 14)), with: .color(.accentColor))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { touch in
                let p = Vec2(Double(touch.location.x), Double(touch.location.y))
                let fraction = rail.nearestFraction(to: box.center + (p - center) / zoom, around: u)
                value = String(format: "%.3f", fraction * 100)
            })
        }.frame(height: 128)
        .accessibilityLabel("路径进度预览")
        .accessibilityValue(value + "%")
    }
}
