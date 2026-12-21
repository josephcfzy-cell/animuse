import SwiftUI

/// Pressure, ink and write-on controls all address source command indices, not
/// display strips. Slider changes coalesce, and presets are single transactions.
struct InkStrokeControls: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    @State private var expanded = false
    @State private var selection: Int?
    @State private var point = 0
    @State private var keyed = false
    @State private var keyedBrush = false
    @State private var confirmReset = false

    private var shapes: [VectorShape] { layer.art?.shapes ?? [] }
    private var index: Int { max(0, min(selection ?? shapes.count-1, shapes.count-1)) }
    private var locked: Bool { vm.project.linkedSceneList.contains { $0.layers.values.contains(layer.id) } }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if shapes.indices.contains(index) {
                let source = shapes[index]
                let profile = source.ink ?? InkProfile()
                VStack(alignment: .leading, spacing: 10) {
                    if locked { Text("关联工程的线条请在源工程中编辑。").foregroundStyle(Theme.secondary) }
                    Stepper("形状 \(index) / \(shapes.count - 1)", value: Binding(get: { index }, set: {
                        selection = $0; point = 0
                    }), in: 0...(shapes.count-1))
                    .accessibilityIdentifier("ink.shape")
                    if !source.commands.isEmpty {
                        if let response = profile.pressureSummary {
                            pressureControls(response, tone:profile.driftSummary)
                        }
                        anchor(source, profile)
                        Divider()
                        brush(profile)
                        Divider()
                        timeline(profile)
                        if source.ink != nil {
                            Button("清除此形状的线型…", role: .destructive) { confirmReset = true }
                                .accessibilityIdentifier("ink.reset")
                        }
                    }
                }
                .disabled(locked)
                .font(.caption)
                .padding(.top, 8)
            }
        } label: {
            Label("笔锋与线条动画", systemImage: "pencil.and.scribble")
                .font(.subheadline.weight(.medium))
        }
        .padding(10)
        .animuseGlass(cornerRadius: 16)
        .accessibilityIdentifier("ink.controls")
        .confirmationDialog("移除这个形状的变宽、色彩、隐藏边和线型帧？", isPresented: $confirmReset) {
            Button("恢复原始描边", role: .destructive) { edit("恢复描边") { try $0.clearInk(shape: index) } }
            Button("取消", role: .cancel) {}
        }
        .onChange(of: vm.selectedPoint) { _, ref in
            if let ref, expanded { select(ref) }
        }
    }

    private func select(_ ref: PointRef) {
        guard shapes.indices.contains(ref.shape), shapes[ref.shape].commands.indices.contains(ref.command) else { return }
        selection = ref.shape
        point = max(0, ref.command - (ref.role == .controlOut ? 1 : 0))
    }

    private func pressureControls(_ response: InkProfile.PressureSummary, tone: InkProfile.DriftSummary?) -> some View {
        let slot = index
        return VStack(alignment:.leading,spacing:6) {
            Text(response.detail).monospacedDigit()
            Slider(value:Binding(get:{ Double(response.strength) },set:{ value in
                let percent = Int(value.rounded())
                guard percent != response.strength else { return }
                edit("压感透明 · \(slot)",coalesce:0.4) {
                    try $0.setPressureOpacity(shape:slot,strength:percent)
                }
            }),in:0...100,step:1)
                .accessibilityLabel("重调压感透明")
                .accessibilityIdentifier("ink.pressureOpacity")
            Text("只改带原始压力的基准点，0% 恢复不透明。笔宽、手动改过透明度的点和笔锋帧不变。")
                .foregroundStyle(Theme.secondary)
            if let tone {
                DisclosureGroup("压感变色") {
                    VStack(alignment:.leading,spacing:6) {
                        Text(tone.detail).monospacedDigit()
                        ColorPicker("主色 · 保持偏移",selection:Binding(get:{
                            Color(hexString:tone.originalRGB)
                        },set:{ color in
                            let rgb = String(color.hexString.prefix(7))
                            guard rgb != tone.originalRGB else { return }
                            edit("压感主色 · \(slot)",coalesce:0.4) {
                                try $0.setPressureSwatch(shape:slot,choice:.primary(rgb))
                            }
                        }),supportsOpacity:false)
                        .accessibilityIdentifier("ink.pressureDrift.primary")
                        ColorPicker("满压色 · 反算 HSV",selection:Binding(get:{
                            Color(hexString:tone.fullRGB)
                        },set:{ color in
                            let rgb = String(color.hexString.prefix(7))
                            guard rgb != tone.fullRGB,
                                  InkStop.Swatch.relative(from:tone.originalRGB,to:rgb) != tone.drift else { return }
                            edit("压感满压色 · \(slot)",coalesce:0.4) {
                                try $0.setPressureSwatch(shape:slot,choice:.full(rgb))
                            }
                        }),supportsOpacity:false)
                        .accessibilityIdentifier("ink.pressureDrift.full")
                        Text("满压色按整数 HSV 偏移近似为 \(tone.fullRGB)，实际各点随笔压变化。切换主色会保留偏移。")
                            .foregroundStyle(Theme.secondary)
                        driftSlider("色相", "hue", \.hue, 180, tone)
                        driftSlider("饱和度", "saturation", \.saturation, 100, tone)
                        driftSlider("明度", "value", \.value, 100, tone)
                        Text("满压时偏移所选度数和百分点，轻按按比例减弱。只改留有原色的基准点，保留透明度、手调点和笔锋帧。")
                            .foregroundStyle(Theme.secondary)
                        Button("恢复压感原色") {
                            edit("恢复压感原色 · \(slot)") { try $0.setPressureDrift(shape:slot,drift:.init()) }
                        }
                        .disabled(tone.drift == .init())
                        .accessibilityIdentifier("ink.pressureDrift.reset")
                    }
                }
                .accessibilityIdentifier("ink.pressureDrift")
            }
        }
        .disabled(layer.tags.contains(where:{ $0.hasPrefix("animuse:linked:") })
                  || layer.jointPatch != nil || vm.project.layer(layer.parentID)?.meshStage != nil)
    }

    private func driftSlider(_ label: String, _ id: String, _ channel: WritableKeyPath<InkStop.Drift,Int>,
                             _ limit: Double, _ tone: InkProfile.DriftSummary) -> some View {
        let slot = index
        let amount = tone.drift[keyPath:channel]
        return HStack(spacing:6) {
            Text(label).frame(width:48,alignment:.leading)
            Slider(value:Binding(get:{ Double(amount) },set:{ value in
                let next = Int(value.rounded())
                guard next != amount else { return }
                edit("压感\(label) · \(slot)",coalesce:0.4) { draft in
                    guard let art = draft.art, art.shapes.indices.contains(slot),
                          var drift = art.shapes[slot].ink?.driftSummary?.drift else { throw InkError.missing }
                    drift[keyPath:channel] = next
                    try draft.setPressureDrift(shape:slot,drift:drift)
                }
            }),in:(-limit)...limit,step:1)
                .accessibilityLabel("压感\(label)")
                .accessibilityIdentifier("ink.pressureDrift." + id)
            Text("\(amount)").monospacedDigit().frame(width:36,alignment:.trailing)
        }
    }

    private func anchor(_ shape: VectorShape, _ profile: InkProfile) -> some View {
        let c = min(point, shape.commands.count-1)
        let command = shape.commands[c]
        let t = keyed ? vm.currentTime : nil
        let pen = profile.stop(c, on: shape, at: t)
        let exists = profile.stops.contains { $0.command == c && InkProfile.same($0.time,t) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Stepper("路径点 \(c) / \(shape.commands.count-1)", value: Binding(get: { c }, set: { point = $0 }),
                        in: 0...(shape.commands.count-1))
                    .accessibilityIdentifier("ink.anchor")
                Button("取选点") {
                    if let ref = vm.selectedPoint { select(ref) }
                }.disabled(vm.selectedPoint == nil)
            }
            if let p = command.endPoint {
                Text(String(format: "源点 (%.1f, %.1f) · 序号从 0 开始", p.x, p.y)).foregroundStyle(Theme.secondary)
                Toggle("当前时间写入笔锋帧", isOn: $keyed)
                    .accessibilityIdentifier("ink.keyStop")
                HStack {
                    ColorPicker("节点颜色", selection: Binding(get: { Color(hexString: pen.hex) }, set: { value in
                        setStop(c, pen.width, value.hexString, t)
                    }), supportsOpacity: true)
                    .accessibilityIdentifier("ink.color")
                    Button(exists ? "移除此点" : "写入此点") {
                        if exists {
                            edit("移除笔锋") { try $0.removeInkStop(shape: index, command: c, time: t) }
                        } else { setStop(c, pen.width, pen.hex, t) }
                    }
                }
                row("笔宽", value: pen.width, maximum: 512, square: true) { width in setStop(c,width,pen.hex,t) }
            } else { Text("闭合边 · 笔锋取自起点").foregroundStyle(Theme.secondary) }
            if case .move = command {
                Text("子路径起点，没有入边。").foregroundStyle(Theme.secondary)
            } else {
                Toggle("隐藏通往此点的边（保留填充）", isOn: Binding(
                    get: { profile.hiddenEdges.contains(c) },
                    set: { hide in edit("切换隐藏边") { try $0.setInkEdge(shape: index, command: c, hidden: hide) } }))
                .accessibilityIdentifier("ink.hideEdge")
            }
        }
    }

    private func setStop(_ c: Int, _ width: Double, _ hex: String, _ time: Double?) {
        edit("笔锋 · \(index):\(c)", coalesce: 0.4) {
            try $0.setInkStop(shape: index, command: c, width: width, hex: hex, time: time)
        }
    }

    private func brush(_ p: InkProfile) -> some View {
        let time = vm.currentTime
        let active = keyedBrush ? p.brush(at: time) :
            InkBrushKey(time: time, jitter: p.jitter, widthNoise: p.widthNoise, colorNoise: p.colorNoise)
        let hasKey = p.brushKeys?.contains { InkProfile.same($0.time,time) } == true
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("手绘笔刷").fontWeight(.medium)
                Spacer()
                Button("铅笔") { strength(p, active, jitter: 1.2, width: 0.35, color: 0.08, presetFPS: 8) }
                Button("平滑") { strength(p, active, jitter: 0, width: 0, color: 0) }
            }
            Toggle("当前时间写入手绘强度键", isOn: $keyedBrush)
                .accessibilityIdentifier("ink.brush.keyed")
            row("抖线", value: active.jitter, maximum: 64, square: true) { strength(p,active,jitter: $0) }
            row("宽度随机", value: active.widthNoise, maximum: 1) { strength(p,active,width: $0) }
            row("色彩漂移", value: active.colorNoise, maximum: 1) { strength(p,active,color: $0) }
            if keyedBrush {
                Button(hasKey ? "删除当前手绘强度键" : "写入当前手绘强度键") {
                    if hasKey {
                        edit("删除手绘强度键") { try $0.removeInkBrushKey(shape:index,time:time) }
                    } else { strength(p,active) }
                }
                .accessibilityIdentifier("ink.brush.commit")
            } else if p.hasBrushKeys {
                Text("已有手绘强度键。基准强度在删除全部强度键后恢复。").foregroundStyle(Theme.secondary)
            }
            clock(p)
            Stepper("随机种子 · \(p.seed)", value: Binding(get: { p.seed }, set: { configure(p, seed: $0) }),
                    in: 0...1_000_000)
            Text("种子与重绘节拍对整个形状生效。未描边的路径以 2 px 深色笔起稿。").foregroundStyle(Theme.secondary)
        }
    }

    private func clock(_ p: InkProfile) -> some View {
        let mode = p.redrawEvery.map { $0 == 0 ? 0 : 1 } ?? -1
        return VStack(alignment:.leading,spacing:6) {
            Picker("重绘节拍",selection:Binding(get:{ mode },set:{ value in
                edit("重绘节拍") { try $0.setInkRedraw(shape:index,everyFrames:value < 0 ? nil : value) }
            })) {
                Text("按秒").tag(-1)
                Text("随动").tag(0)
                Text("按帧").tag(1)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("ink.brush.clock")
            if let frames = p.redrawEvery {
                if frames > 0 {
                    Stepper("每 \(frames) 帧重绘",value:Binding(get:{ frames },set:{ value in
                        edit("重绘帧距",coalesce:0.4) { try $0.setInkRedraw(shape:index,everyFrames:value) }
                    }),in:1...240)
                    .accessibilityIdentifier("ink.brush.frames")
                } else {
                    Text("笔画姿势或位置变化才重绘，停住时保留纹理。").foregroundStyle(Theme.secondary)
                }
            } else {
                row("每秒重绘",value:p.fps,maximum:60) { configure(p,fps:$0.rounded()) }
                Text("每秒 0 次冻结纹理，强度仍可动画。").foregroundStyle(Theme.secondary)
            }
        }
    }

    private func strength(_ p: InkProfile, _ active: InkBrushKey, jitter: Double? = nil,
                          width: Double? = nil, color: Double? = nil, presetFPS: Double? = nil) {
        if keyedBrush {
            let time = vm.currentTime
            edit("手绘强度 · \(index) · \(time)", coalesce: 0.4) {
                try $0.setInkBrushKey(shape:index, time:time, jitter:jitter ?? active.jitter,
                                     widthNoise:width ?? active.widthNoise, colorNoise:color ?? active.colorNoise)
            }
        } else {
            configure(p,jitter:jitter,width:width,color:color,fps:presetFPS)
        }
    }

    private func configure(_ p: InkProfile, jitter: Double? = nil, width: Double? = nil, color: Double? = nil,
                           fps: Double? = nil, seed: Int? = nil) {
        edit("手绘笔刷 · \(index)", coalesce: 0.4) {
            try $0.setInkBrush(shape: index, jitter: jitter ?? p.jitter, widthNoise: width ?? p.widthNoise,
                               colorNoise: color ?? p.colorNoise, seed: seed ?? p.seed, fps: fps ?? p.fps)
        }
    }

    private func timeline(_ p: InkProfile) -> some View {
        let t = vm.currentTime
        let k = p.sample(at: t)
        let brushTimes = p.brushKeys?.map(\.time) ?? []
        let times = Set(p.keys.map(\.time) + p.stops.compactMap(\.time) + brushTimes).sorted()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("沿路径显露").fontWeight(.medium)
                Spacer()
                Button("一秒写入") {
                    let end = min(vm.project.duration, t+1)
                    edit("写入笔划") { layer in
                        try layer.setInkKey(shape:index,time:t,end:0,widthScale:k.widthScale,flow:k.route,stagger:k.spacing)
                        try layer.setInkKey(shape:index,time:end,end:1,widthScale:k.widthScale,flow:k.route,stagger:k.spacing)
                    }
                }
                .disabled(vm.project.duration-t < 1e-6 || p.keys.contains { t < $0.time && $0.time < min(vm.project.duration, t+1) })
                .accessibilityIdentifier("ink.writeOn")
            }
            HStack {
                Slider(value: Binding(get: { t }, set: { value in
                    vm.pause()
                    let fps = max(1,vm.project.frameRate)
                    vm.scrub(to: (value*fps).rounded()/fps)
                }), in: 0...max(vm.project.duration,0.001))
                .accessibilityLabel("线条动画时间")
                Text(String(format: "%.2fs", t)).monospacedDigit()
            }
            Picker("书写方向", selection: Binding(get: { k.route }, set: { setKey(k,t,flow:$0) })) {
                ForEach(InkFlow.allCases, id: \.self) { flow in Text(flow.label).tag(flow) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("ink.flow")
            if k.route.perPath {
                row("分笔错峰", value:k.spacing, maximum:0.95) { setKey(k,t,stagger:$0) }
                Text("0 为同步。错峰 0.4 表示最后一笔从总进度的 40% 开始。交替时首笔正写。").foregroundStyle(Theme.secondary)
            }
            Text("此处调整会写入当前显露帧。方向与错峰保持到下一键。").foregroundStyle(Theme.secondary)
            row("起笔", value: k.start, maximum: 1) { setKey(k,t,start: min($0,k.end)) }
            row("收笔", value: k.end, maximum: 1) { setKey(k,t,end: max($0,k.start)) }
            row("宽度倍率", value: k.widthScale, maximum: 8) { setKey(k,t,scale: $0) }
            if p.keys.contains(where: { InkProfile.same($0.time,t) }) {
                Button("删除当前显露帧") { edit("删除显露帧") { try $0.removeInkKey(shape: index,time: t) } }
            } else { Button("写入当前显露帧") { setKey(k,t) } }
            if !times.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(times, id: \.self) { at in
                            Button(String(format: "%.2fs",at)) { vm.pause(); vm.scrub(to: at) }
                                .buttonStyle(.bordered)
                                .tint(InkProfile.same(t,at) ? Theme.accent : Theme.blue)
                        }
                    }
                }
            }
        }
    }

    private func setKey(_ k: InkKey, _ t: Double, start: Double? = nil, end: Double? = nil, scale: Double? = nil,
                        flow: InkFlow? = nil, stagger: Double? = nil) {
        let route = flow ?? k.route
        edit("线型帧 · \(index) · \(t)", coalesce: 0.4) {
            try $0.setInkKey(shape:index, time:t, start:start ?? k.start, end:end ?? k.end,
                             widthScale:scale ?? k.widthScale, flow:route, stagger:route.perPath ? (stagger ?? k.spacing) : 0)
        }
    }

    private func row(_ label: String, value: Double, maximum: Double, square: Bool = false,
                     set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(label).frame(width: 56, alignment: .leading)
            Slider(value: Binding(get: { square ? sqrt(value) : value }, set: {
                set(min(maximum, ((square ? $0*$0 : $0)*100).rounded()/100))
            }), in: 0...(square ? sqrt(maximum) : maximum))
            .accessibilityLabel(label)
            Text(String(format: "%.2f",value)).monospacedDigit().frame(width: 48, alignment: .trailing)
        }
    }

    private func edit(_ label: String, coalesce: Double = 0, _ mutation: (inout Layer) throws -> Void) {
        vm.pause()
        guard !locked, var draft = vm.project.layer(layer.id) else { return }
        do {
            try mutation(&draft)
            vm.mutate(label: label, coalesce: coalesce) { project in
                if let i = project.layerIndex(draft.id) { project.layers[i] = draft }
            }
        } catch { vm.showToast(error.localizedDescription, error: true) }
    }
}
