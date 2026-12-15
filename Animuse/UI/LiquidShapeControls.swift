import SwiftUI

private extension LiquidOperation {
    var liquidTitle: String {
        switch self {
        case .normal: return "普通"
        case .add: return "合并"
        case .subtract: return "相减"
        case .intersect: return "相交"
        case .clip: return "裁剪"
        case .clipInk: return "裁剪保留笔触"
        case .blend: return "融合"
        }
    }
}

/// The inspector edits original operands, not the flattened display contour.
/// Centralized transactions make each discrete edit one undoable change.
struct LiquidShapeControls: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    @State private var selected: Int?
    @State private var expanded = false
    @State private var nudge = 8.0
    @State private var animate = false
    @State private var animateRadius = false

    private var shapes: [VectorShape] { layer.art?.shapes ?? [] }
    private var index: Int { max(0, min(selected ?? (shapes.count - 1), shapes.count - 1)) }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if shapes.indices.contains(index) {
                let shape = shapes[index]
                VStack(alignment: .leading, spacing: 9) {
                    chooseShape
                    modePicker(shape)
                    if shape.liquidMode == .normal {
                        Toggle("空心描边", isOn: Binding(get: { shape.liquidHollow == true }, set: { flag in
                            configure(.normal, hollow: flag)
                        })).accessibilityIdentifier("liquid.hollow")
                    } else if shape.liquidMode.isClip {
                        Text(shape.liquidMode == .clipInk
                             ? "只显示底形内的原笔触和填色，剪切边不会新增描线。"
                             : "在底形内部显示填色，不在剪切边生成描线。")
                            .foregroundStyle(Theme.secondary)
                    } else {
                        radiusControls(shape)
                    }
                    motion
                    Text("序号从 0 开始。普通形状作为底形，其后先按顺序合并、相减和融合，再相交，最后裁剪。原路径可在节点工具中继续编辑。")
                        .foregroundStyle(Theme.secondary)
                }.font(.caption).padding(.top, 6)
            }
        } label: {
            Label("液态形状", systemImage: "circle.hexagongrid")
                .font(.subheadline.weight(.medium))
        }
        .padding(10)
        .animuseGlass(cornerRadius: 16)
        .accessibilityIdentifier("liquid.controls")
    }

    private var chooseShape: some View {
        HStack {
            Menu {
                ForEach(shapes.indices, id: \.self) { i in
                    Button("\(i) · \(shapes[i].liquidMode.liquidTitle)  \(shapes[i].fillHex)") { selected = i }
                }
            } label: { Label("形状 \(index) / \(shapes.count - 1)", systemImage: "square.stack") }
                .accessibilityIdentifier("liquid.source")
            Spacer()
            Menu {
                Button("添加圆形") { add(circle: true) }
                Button("添加矩形") { add(circle: false) }
                Button("添加复合圆环") { add(circle: true, ring: true) }
            } label: { Label("加形状", systemImage: "plus") }
                .disabled(layer.hasPointKeys || layer.weightOverrides?.isEmpty == false)
                .accessibilityIdentifier("liquid.add")
        }
    }

    private func modePicker(_ shape: VectorShape) -> some View {
        HStack {
            Picker("合成", selection: Binding(get: { shape.liquidMode }, set: { mode in
                configure(mode, radius: mode == .normal || mode.isClip ? 0 : shape.liquidRounding ?? 0)
            })) {
                ForEach(LiquidOperation.allCases, id: \.self) { mode in
                    Text(mode.liquidTitle).tag(mode)
                }
            }.pickerStyle(.menu).disabled(index == 0)
                .accessibilityIdentifier("liquid.mode")
            ColorPicker("填色", selection: Binding(get: { Color(hexString: shape.fillHex) }, set: { color in
                let i = index
                _ = edit("填色", coalesce: 0.45) { value in
                    guard value.art?.shapes.indices.contains(i) == true else { throw LiquidShapeError.index }
                    value.art?.shapes[i].fillHex = color.hexString
                    value.art?.shapes[i].gradient = nil
                    value.art?.shapes[i].paintStyle = nil
                }
            }), supportsOpacity: false)
            .labelsHidden()
            .disabled(shape.liquidMode != .normal && !shape.liquidMode.isClip)
        }
    }

    private func radiusControls(_ shape: VectorShape) -> some View {
        let blend = shape.liquidMode == .blend
        let label = blend ? "融合半径" : "接缝圆角"
        let slot = index
        let t = vm.currentTime
        let track = shape.liquidRadiusTrack
        let radius = track?.value(at: t) ?? shape.liquidRounding ?? (blend ? 12 : 0)
        let writing = animateRadius || track != nil
        return VStack(alignment: .leading, spacing: 6) {
            Stepper(label + " · " + String(format: "%.1f px", radius), value: Binding(
                get: { radius },
                set: { width in
                    if writing {
                        _ = edit("液态半径键") { try $0.keyLiquidRadius(at: slot, radius: width, time: t) }
                    } else { configure(shape.liquidMode, radius: width) }
                }), in: (blend ? 1.0 : 0.0)...128, step: 1)
                .accessibilityIdentifier("liquid.rounding")
            Toggle("在当前时间写入半径键", isOn: Binding(
                get: { writing }, set: { animateRadius = $0 }))
                .disabled(track != nil)
                .accessibilityIdentifier("liquid.radiusAnimate")
            if writing {
                HStack {
                    Button("定键") {
                        _ = edit("液态半径键") { try $0.keyLiquidRadius(at: slot, radius: radius, time: t) }
                    }.accessibilityIdentifier("liquid.radiusCapture")
                    if let track {
                        Button("删此键") {
                            _ = edit("删除液态半径键") { try $0.removeLiquidRadius(at: slot, time: t) }
                        }.disabled(track.key(at: t, tolerance: 1e-8) == nil)
                        .accessibilityIdentifier("liquid.radiusRemove")
                        Button("清除半径键", role: .destructive) {
                            if edit("清除液态半径键", { try $0.removeLiquidRadius(at: slot) }) {
                                animateRadius = false
                            }
                        }.accessibilityIdentifier("liquid.radiusClear")
                        Text("\(track.keys.count) 键").foregroundStyle(Theme.secondary)
                    }
                }.buttonStyle(.bordered)
            }
        }
    }

    private var motion: some View {
        VStack(alignment: .leading, spacing: 7) {
            Stepper("位移步长 · \(Int(nudge))", value: $nudge, in: 1...128)
            HStack(spacing: 8) {
                action("arrow.left", "左移", Vec2(-nudge, 0))
                action("arrow.up", "上移", Vec2(0, -nudge))
                action("arrow.down", "下移", Vec2(0, nudge))
                action("arrow.right", "右移", Vec2(nudge, 0))
                action("minus.magnifyingglass", "缩小", .zero, scale: 1 / 1.1)
                action("plus.magnifyingglass", "放大", .zero, scale: 1.1)
            }
            .buttonStyle(.bordered)
            Toggle("在当前时间写入节点帧", isOn: Binding(
                get: { animate || layer.hasPointKeys },
                set: { animate = $0 }))
                .disabled(layer.hasPointKeys)
                .accessibilityIdentifier("liquid.key")
        }
    }

    private func action(_ icon: String, _ label: String, _ delta: Vec2, scale: Double = 1) -> some View {
        Button {
            let i = index
            let time = (animate || layer.hasPointKeys) ? vm.currentTime : nil
            _ = edit("变换液态形状") { try $0.moveLiquidShape(at: i, by: delta, scale: scale, time: time) }
        } label: { Image(systemName: icon).frame(maxWidth: .infinity) }
        .accessibilityLabel(label)
    }

    private func configure(_ mode: LiquidOperation, radius: Double = 0, hollow: Bool = false) {
        let i = index
        do {
            selected = try vm.arrangeLiquidShape(layerID: layer.id, index: i, operation: mode, rounding: radius, hollow: hollow)
        } catch { vm.showToast(error.localizedDescription, error: true) }
    }

    private func add(circle: Bool, ring:Bool = false) {
        let rect = VectorArt.computeBounds([shapes[index]])
        let center = rect.center + Vec2(rect.width * 0.23, 0)
        let radius = max(4, min(rect.width, rect.height) * 0.32)
        var commands = circle ? Shapes.circle(center: center, r: radius)
                              : Shapes.rect(Rect(center: center, size: Vec2(radius * 2, radius * 2)))
        if ring {
            // Reflection reverses the inner winding, leaving a real hole
            // in the same editable compound operand (nonzero fill rule).
            let mirror = AffineTransform.translation(center) * .scale(-1,1) * .translation(-center)
            commands += VectorArt.transformed(Shapes.circle(center:center,r:radius*0.55),by:mirror)
        }
        let source = VectorShape(fillHex: "#FFAA54", commands: commands)
        let next = shapes.count
        if edit("添加形状", { try $0.appendLiquidSource(source, operation: .normal) }) { selected = next }
    }

    private func edit(_ label: String, coalesce: Double = 0,
                      _ block: (inout Layer) throws -> Void) -> Bool {
        vm.pause()
        guard var value = vm.project.layer(layer.id), value.kind == .vector else { return false }
        guard !vm.project.linkedSceneList.contains(where: { $0.layers.values.contains(value.id) }),
              !value.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
              vm.project.layer(value.parentID)?.meshStage == nil else {
            vm.showToast(ShapeStackEdit.Problem.locked.localizedDescription, error: true)
            return false
        }
        do {
            try block(&value)
            if let art = value.art, art.hasLiquidShapes {
                try art.validateLiquidShapes()
                if art.hasInk { try art.validateInk() }
            }
            vm.mutate(label: label, coalesce: coalesce) { p in
                if let i = p.layerIndex(value.id) { p.layers[i] = value }
            }
            return true
        } catch {
            vm.showToast(error.localizedDescription, error: true)
            return false
        }
    }
}
