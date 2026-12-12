import SwiftUI

/// Horizontal tool strip (bones · draw · edit) shown under the top bar.
struct ToolStrip: View {
    @EnvironmentObject var vm: AppModel
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Tool.allCases) { t in
                    Button {
                        vm.tool = t
                        vm.savePlannerSettings()
                        if t == .points { vm.pointMode = .move }
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: t.icon).font(.footnote)
                            Text(t.title).font(.system(size: 9))
                        }
                        .frame(width: 44, height: 40)
                        .background(vm.tool == t ? Theme.accent.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(vm.tool == t ? Theme.accent : Theme.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tool.\(t.rawValue)")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
        }
        .background(Theme.panel)
    }
}

/// Floating options for the active paint tool.
struct ToolOptionsBar: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        Group {
            switch vm.tool {
            case .draw: drawOptions
            case .points: pointOptions
            case .weight: weightOptions
            case .scatter: scatterOptions
            default: EmptyView()
            }
        }
        .font(.caption2)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
    }

    private var colorPicker: some View {
        ColorPicker("", selection: Binding(get: { Color(hexString: vm.brushColor) }, set: { vm.brushColor = $0.hexString }), supportsOpacity: false)
            .labelsHidden().frame(width: 26)
    }

    private var drawOptions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ColorPicker("", selection: Binding(get: { Color(hexString: vm.brushColor) }, set: { vm.brushColor = $0.hexString }), supportsOpacity: false).labelsHidden().frame(width: 26)
                miniSlider("粗细", value: $vm.brushWidth, range: 1...60, unit: "px")
                Toggle("填充", isOn: $vm.brushFill).toggleStyle(.button).tint(vm.brushFill ? Theme.accent : Theme.secondary)
                Toggle("平滑", isOn: $vm.brushSmooth).toggleStyle(.button).tint(vm.brushSmooth ? Theme.accent : Theme.secondary)
                Toggle("接到上一层", isOn: $vm.brushAppend).toggleStyle(.button).tint(vm.brushAppend ? Theme.accent : Theme.secondary)
            }
        }
    }

    private var pointOptions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Picker("", selection: $vm.pointMode) {
                    ForEach(PointMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).frame(width: 150)
                Button("闭合/打开路径") { vm.toggleClosePath() }.buttonStyle(.bordered)
                if vm.editableArt == nil { Text("先在图层里选一个矢量图层").foregroundStyle(Theme.secondary) }
            }
        }
    }

    private var weightOptions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let layer = vm.selectedLayerForWeights {
                    Menu {
                        ForEach(layer.boundBoneIDs, id: \.self) { id in
                            if let b = vm.project.bone(id) {
                                Button(b.name) { vm.weightBoneID = id }
                            }
                        }
                    } label: {
                        Label(vm.project.bone(vm.weightBoneID ?? layer.boundBoneIDs.first ?? UUID())?.name ?? "选骨骼", systemImage: "bone")
                    }
                    .frame(width: 110)
                    Picker("", selection: $vm.weightAdd) { Text("加权重").tag(true); Text("减权重").tag(false) }
                        .pickerStyle(.segmented).frame(width: 120)
                    Toggle("热力图", isOn: $vm.weightHeatMap).toggleStyle(.button).tint(vm.weightHeatMap ? Theme.accent : Theme.secondary)
                    miniSlider("半径", value: $vm.weightRadius, range: 10...400, unit: "px")
                    Button("重置") { vm.resetWeights() }.buttonStyle(.bordered)
                } else {
                    Text("选中一个已绑定骨骼的图层，然后涂刷权重").foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    private var scatterOptions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(PropFactory.names, id: \.self) { n in
                        Button(PropFactory.labels[n] ?? n) { vm.scatterSprite = n }
                    }
                } label: {
                    Label(PropFactory.labels[vm.scatterSprite] ?? vm.scatterSprite, systemImage: "sparkles")
                }
                .frame(width: 84)
                ColorPicker("", selection: Binding(get: { Color(hexString: vm.scatterColor) }, set: { vm.scatterColor = $0.hexString }), supportsOpacity: false).labelsHidden().frame(width: 26)
                miniSlider("范围", value: $vm.scatterRadius, range: 8...300, unit: "px")
                miniSlider("大小", value: $vm.scatterSize, range: 16...300, unit: "px")
                Button("新散布层") { vm.startNewScatterLayer() }.buttonStyle(.bordered)
            }
        }
    }

    private func miniSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(Theme.secondary)
            Slider(value: value, in: range).frame(width: 90)
            Text("\(Int(value.wrappedValue))\(unit)").monospacedDigit().foregroundStyle(Theme.secondary).frame(width: 44, alignment: .leading)
        }
    }
}

/// Draggable cubic-bezier curve editor (0…1 grid, y may overshoot).
struct CurveEditor: View {
    var cp1: Vec2
    var cp2: Vec2
    var others: [(Vec2, Vec2)] = []
    var onChange: (Vec2, Vec2) -> Void
    @State private var dragging: Int = 0
    @State private var x1 = ""
    @State private var y1 = ""
    @State private var x2 = ""
    @State private var y2 = ""
    private let side: CGFloat = 150

    init(cp1: Vec2, cp2: Vec2, others: [(Vec2, Vec2)] = [], onChange: @escaping (Vec2, Vec2) -> Void) {
        self.cp1 = cp1
        self.cp2 = cp2
        self.others = others
        self.onChange = onChange
    }

    private func syncFields() {
        if dragging == 0 {
            x1 = String(format: "%.2f", cp1.x); y1 = String(format: "%.2f", cp1.y)
            x2 = String(format: "%.2f", cp2.x); y2 = String(format: "%.2f", cp2.y)
        }
    }

    private var numberFields: some View {
        HStack(spacing: 6) {
            Text("cp1").font(.caption2).foregroundStyle(Theme.secondary)
            field($x1) { v in onChange(Vec2(v, cp1.y), cp2) }
            field($y1) { v in onChange(Vec2(cp1.x, v), cp2) }
            Text("cp2").font(.caption2).foregroundStyle(Theme.secondary)
            field($x2) { v in onChange(cp1, Vec2(v, cp2.y)) }
            field($y2) { v in onChange(cp1, Vec2(cp2.x, v)) }
        }
        .onAppear(perform: syncFields)
        .onChange(of: cp1) { _, _ in syncFields() }
        .onChange(of: cp2) { _, _ in syncFields() }
    }

    private func field(_ text: Binding<String>, _ apply: @escaping (Double) -> Void) -> some View {
        TextField("0", text: text, onCommit: { if let v = Double(text.wrappedValue.replacingOccurrences(of: ",", with: ".")) { apply(max(-1, min(2, v))) } })
            .textFieldStyle(.roundedBorder).frame(width: 44).font(.caption2.monospacedDigit())
            .onSubmit { if let v = Double(text.wrappedValue.replacingOccurrences(of: ",", with: ".")) { apply(max(-1, min(2, v))) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Canvas { ctx, size in
                let s = min(size.width, size.height)
                func pt(_ v: Vec2) -> CGPoint { CGPoint(x: CGFloat(v.x) * s, y: s - CGFloat(v.y) * s) }
                ctx.fill(Path(CGRect(x: 0, y: 0, width: s, height: s)), with: .color(Theme.card))
                for i in 1...4 {
                    let p = CGFloat(i) / 5 * s
                    ctx.stroke(Path(CGRect(x: p, y: 0, width: 0, height: s)), with: .color(Theme.stroke), lineWidth: 1)
                    ctx.stroke(Path(CGRect(x: 0, y: p, width: s, height: 0)), with: .color(Theme.stroke), lineWidth: 1)
                }
                var curve = Path()
                let steps = 40
                let bz = CubicBezier(cp1: cp1, cp2: cp2)
                for k in 0...steps {
                    let x = Double(k) / Double(steps)
                    let y = bz.value(x: x)
                    let q = pt(Vec2(x, y))
                    if k == 0 { curve.move(to: q) } else { curve.addLine(to: q) }
                }
                for (a, b) in others {
                    var c2 = Path()
                    let bz2 = CubicBezier(cp1: a, cp2: b)
                    for k2 in 0...steps {
                        let x = Double(k2) / Double(steps)
                        let q = pt(Vec2(x, bz2.value(x: x)))
                        if k2 == 0 { c2.move(to: q) } else { c2.addLine(to: q) }
                    }
                    ctx.stroke(c2, with: .color(Theme.secondary.opacity(0.5)), lineWidth: 1)
                }
                ctx.stroke(curve, with: .color(Theme.accent), lineWidth: 2)
                let o = pt(Vec2(0, 0)), e = pt(Vec2(1, 1)), a = pt(cp1), b = pt(cp2)
                var arm = Path(); arm.move(to: o); arm.addLine(to: a); arm.move(to: e); arm.addLine(to: b)
                ctx.stroke(arm, with: .color(Theme.secondary), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                for (p, sel) in [(a, dragging == 1), (b, dragging == 2)] {
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(sel ? Theme.accent : Theme.text))
                }
            }
            .frame(width: side, height: side)
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let x = max(0, min(1, Double(v.location.x / side)))
                let y = max(-0.5, min(1.5, Double(1 - v.location.y / side)))
                let p = Vec2(x, y)
                let a = pt(v.startLocation)
                if dragging == 0 {
                    let d1 = hypot(a.x - cp1.x, a.y - cp1.y), d2 = hypot(a.x - cp2.x, a.y - cp2.y)
                    dragging = d1 <= d2 ? 1 : 2
                }
                if dragging == 1 { onChange(Vec2(max(0, min(1, p.x)), p.y), cp2) } else { onChange(cp1, Vec2(max(0, min(1, p.x)), p.y)) }
            }.onEnded { _ in dragging = 0 })
            numberFields
            HStack(spacing: 6) {
                ForEach([("Snappy", CubicBezier.snappy), ("Smooth", .smooth), ("Heavy", .heavy), ("Overshoot", .overshoot)], id: \.0) { name, preset in
                    Chip(text: name) { onChange(preset.cp1, preset.cp2) }
                }
            }
        }
    }

    private func pt(_ p: CGPoint) -> Vec2 { Vec2(Double(p.x / side), Double(1 - p.y / side)) }
}
