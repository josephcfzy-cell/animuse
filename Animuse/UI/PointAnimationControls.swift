import SwiftUI

/// The playhead stays reachable while dragging a point; switching to Timeline
/// and back is not required for each pose.
struct PointAnimationControls: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    @State private var confirmBake = false
    @State private var showGroup = false
    @State private var showPrecision = false
    @State private var showShapeStack = false
    @State private var showPointColors = false

    private var current: VectorPointKey? { layer.pointAnimation?.key(at: vm.currentTime) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("节点动画", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button(layer.hasPointKeys ? "编辑节点" : "开始打帧") {
                    if !layer.hasPointKeys && !capture() { return }
                    edit()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("point.edit")
            }
            Button { vm.pause(); showPrecision = true } label: {
                Label("精调路径／补间／焊接／磁笔…",systemImage:"pencil.tip")
            }.buttonStyle(.bordered).accessibilityIdentifier("vectorEdit.open")
                .sheet(isPresented:$showPrecision) { VectorAuthoringSheet(layerID:layer.id).environmentObject(vm) }
            Button { vm.pause(); showGroup = true } label: {
                Label("点群变形／恢复…", systemImage: "point.3.connected.trianglepath.dotted")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("pointgroup.open")
            .sheet(isPresented: $showGroup) { PointGroupSheet(layerID: layer.id).environmentObject(vm) }
            if layer.art?.shapes.contains(where:PointColors.permits) == true {
                Button { vm.pause(); showPointColors = true } label: {
                    Label("点色填充…",systemImage:"paintpalette")
                }.buttonStyle(.bordered).accessibilityIdentifier("pointColors.open")
                    .sheet(isPresented:$showPointColors) { PointColorSheet(layerID:layer.id).environmentObject(vm) }
            }
            if (layer.art?.shapes.count ?? 0) >= 2 {
                Button { vm.pause(); showShapeStack = true } label: {
                    Label("重排矢量形状…",systemImage:"square.3.layers.3d")
                }.buttonStyle(.bordered).accessibilityIdentifier("shapeStack.open")
                    .sheet(isPresented:$showShapeStack) { ShapeStackSheet(layerID:layer.id).environmentObject(vm) }
            }
            if let animation = layer.pointAnimation, !animation.keys.isEmpty {
                transport
                Toggle("修正原画与所有形状帧",isOn:Binding(
                    get:{ vm.correctPointPoseLayer == layer.id },
                    set:{ vm.correctPointPoseLayer = $0 ? layer.id : nil; if $0 { edit() } }
                ))
                HStack {
                    Button { capture() } label: { Label("写入形状帧", systemImage: "key") }
                        .disabled(current != nil)
                        .accessibilityIdentifier("point.capture")
                    Spacer()
                    Menu {
                        Button("烘焙当前形状…") { confirmBake = true }
                        if let key = current {
                            Button("删除当前帧", role: .destructive) {
                                change("删除形状帧") { $0.removePointKey(key.id) }
                            }
                        }
                    } label: { Label("更多", systemImage: "ellipsis.circle") }
                    .accessibilityIdentifier("point.more")
                }
                .buttonStyle(.bordered)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(animation.keys) { key in
                            Button(String(format: "%.2fs", key.time)) {
                                vm.pause(); vm.scrub(to: key.time)
                            }
                            .buttonStyle(.bordered)
                            .monospacedDigit()
                            .tint(key.id == current?.id ? Theme.accent : Theme.blue)
                        }
                    }
                }
                if let key = current { interpolation(key) }
                Text("换时间后拖动白色锚点或蓝色控制柄，会自动写入形状帧。在「精调路径」增删可保留节点帧；普通画布增删需先烘焙。")
                    .foregroundStyle(Theme.secondary)
            }
        }
        .font(.caption)
        .padding(10)
        .animuseGlass(cornerRadius: 16)
        .confirmationDialog("保留当前形状，移除本层所有节点帧？", isPresented: $confirmBake) {
            Button("烘焙当前形状", role: .destructive) {
                let t = vm.currentTime
                change("烘焙节点动画") { $0.bakePointShape(at: t) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var transport: some View {
        HStack {
            Button { vm.pause(); vm.stepFrames(-1) } label: { Image(systemName: "backward.frame") }
                .accessibilityLabel("上一帧")
            Slider(value: Binding(get: { vm.currentTime }, set: { t in
                vm.pause()
                let fps = max(1,vm.project.frameRate)
                vm.scrub(to: (t * fps).rounded() / fps)
            }), in: 0...max(0.001, vm.project.duration))
            .accessibilityLabel("节点动画时间")
            .accessibilityIdentifier("point.playhead")
            Button { vm.pause(); vm.stepFrames(1) } label: { Image(systemName: "forward.frame") }
                .accessibilityLabel("下一帧")
            Text(String(format: "%.2fs", vm.currentTime)).monospacedDigit()
        }
        .buttonStyle(.plain)
    }

    private func interpolation(_ key: VectorPointKey) -> some View {
        HStack {
            Text("到下一帧")
            Spacer()
            Menu(key.hold ? "保持" : key.easing.displayName) {
                Button("保持") { setCurve(key, easing: nil) }
                ForEach(Easing.allCases.filter { $0 != .bezier }, id: \.self) { curve in
                    Button(curve.displayName) { setCurve(key, easing: curve) }
                }
            }
            .accessibilityIdentifier("point.easing")
        }
    }

    private func setCurve(_ key: VectorPointKey, easing: Easing?) {
        change("节点缓动") { value in
            guard var track = value.pointAnimation, let i = track.keys.firstIndex(where: { $0.id == key.id }) else { return }
            track.keys[i].hold = easing == nil
            if let easing { track.keys[i].easing = easing }
            value.pointAnimation = track
        }
    }

    private func edit() {
        vm.pause()
        vm.tool = .points
        vm.pointMode = .move
        vm.selectedPoint = nil
    }

    @discardableResult
    private func capture() -> Bool {
        let t = vm.currentTime
        return change("写入形状帧") { try $0.capturePointKey(at: t) }
    }

    @discardableResult
    private func change(_ label: String, _ block: (inout Layer) throws -> Void) -> Bool {
        vm.pause()
        guard var next = vm.project.layer(layer.id) else { return false }
        do {
            try block(&next)
            vm.mutate(label: label, coalesce: 0) { p in
                if let i = p.layerIndex(next.id) { p.layers[i] = next }
            }
            return true
        } catch { vm.showToast(error.localizedDescription, error: true); return false }
    }
}
