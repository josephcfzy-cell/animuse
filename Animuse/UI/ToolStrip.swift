import SwiftUI

/// Scroll only when the eight touch targets cannot fit at the current text size.
struct ToolStrip: View {
    @EnvironmentObject var vm: AppModel
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(vm.deskLayout.strip.compactMap { Tool(rawValue:$0.rawValue) }) { t in
                        Button {
                            if let command = EditorDesk.Command(rawValue:t.rawValue) { vm.dispatchDesk(command) }
                        } label: {
                            EditorChoiceLabel(title: t.title, icon: t.icon, selected: vm.tool == t,
                                              count: Tool.allCases.count)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t.title)
                        .accessibilityAddTraits(vm.tool == t ? .isSelected : [])
                        .accessibilityIdentifier("tool.\(t.rawValue)")
                        .id(t.id)
                    }
                }
            }
            .onAppear { proxy.scrollTo(vm.tool.id, anchor: .center) }
            .onChange(of:vm.tool) { _, tool in proxy.scrollTo(tool.id,anchor:.center) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(3)
        .animuseGlass(cornerRadius: 24)
    }
}

/// Floating options for the active paint tool.
struct ToolOptionsBar: View {
    @EnvironmentObject var vm: AppModel
    @State private var bucketSource: Layer?
    @State private var showBrushShelf = false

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
        .fixedSize(horizontal: false, vertical: true)
        .font(.caption)
        .padding(.horizontal, 12)
        .frame(minHeight: 46)
        .animuseGlass(cornerRadius: 22)
        .sheet(isPresented:$showBrushShelf) { BrushShelf().environmentObject(vm) }
        .sheet(item:$bucketSource) { source in
            VectorBucketSheet(layerID:source.id).environmentObject(vm)
        }
    }

    private var drawOptions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button {
                    vm.pause()
                    showBrushShelf = true
                } label: {
                    Label(vm.useVectorBrush ? vm.vectorBrush.tip.title : "画笔库", systemImage: "paintbrush.pointed")
                }.buttonStyle(.bordered).accessibilityIdentifier("brush.shelf")
                if vm.useVectorBrush {
                    BrushQuickBar()
                } else {
                    ColorPicker("画笔颜色", selection: Binding(get: { Color(hexString: vm.brushColor) }, set: { vm.brushColor = $0.hexString }), supportsOpacity: false)
                        .labelsHidden().frame(minWidth: 36, minHeight: 44).accessibilityLabel("画笔颜色")
                    miniSlider("粗细", value: $vm.brushWidth, range: 1...60, unit: "px")
                    Picker("绘制辅助", selection: $vm.drawingGuide) {
                        ForEach(DrawingGuide.allCases) { guide in Text(guide.title).tag(guide) }
                    }.pickerStyle(.menu).accessibilityIdentifier("drawing.guide")
                    CanvasSnapMenu()
                    if vm.drawingGuide == .freehand {
                        Toggle("填充", isOn: $vm.brushFill).toggleStyle(.button).tint(vm.brushFill ? Theme.accent : Theme.secondary)
                        Toggle("平滑", isOn: $vm.brushSmooth).toggleStyle(.button).tint(vm.brushSmooth ? Theme.accent : Theme.secondary)
                    }
                    Toggle("接到上一层", isOn: $vm.brushAppend).toggleStyle(.button).tint(vm.brushAppend ? Theme.accent : Theme.secondary)
                }
            }
        }
    }

    private var pointOptions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Picker("路径点操作", selection: $vm.pointMode) {
                    ForEach(PointMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).frame(minWidth: 150)
                CanvasSnapMenu()
                Button("闭合/打开路径") { vm.toggleClosePath() }.buttonStyle(.bordered)
                if let name = vm.selectedLayer, name.kind == .vector {
                    Button("矢量桶填色…") { vm.pause(); bucketSource = name }
                        .buttonStyle(.bordered).accessibilityIdentifier("bucket.open")
                }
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
                        let boneID = vm.weightBoneID.flatMap { layer.boundBoneIDs.contains($0) ? $0 : nil }
                            ?? layer.boundBoneIDs.first
                        Label(boneID.flatMap { vm.project.bone($0)?.name } ?? "选骨骼", systemImage: "bone")
                            .lineLimit(1)
                    }
                    .frame(maxWidth: 160)
                    Picker("权重方向", selection: $vm.weightAdd) { Text("加权重").tag(true); Text("减权重").tag(false) }
                        .pickerStyle(.segmented).frame(minWidth: 136)
                    Toggle("热力图", isOn: $vm.weightHeatMap).toggleStyle(.button).tint(vm.weightHeatMap ? Theme.accent : Theme.secondary)
                    miniSlider("半径", value: $vm.weightRadius, range: 10...400, unit: "px")
                    if layer.kind == .vector,layer.bindingMode == .smooth {
                        let sources = vm.project.sortedLayers.filter { candidate in
                            candidate.id != layer.id && candidate.kind == .vector &&
                                candidate.bindingMode == .smooth && candidate.weightOverrides?.isEmpty == false &&
                                Set(candidate.skinBaseIDs) == Set(layer.skinBaseIDs)
                        }
                        if !sources.isEmpty {
                            Menu("迁移权重") {
                                ForEach(sources) { source in
                                    Button(source.name) { vm.transferWeights(from:source.id,to:layer.id) }
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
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
                ColorPicker("散布颜色", selection: Binding(get: { Color(hexString: vm.scatterColor) }, set: { vm.scatterColor = $0.hexString }), supportsOpacity: false)
                    .labelsHidden().frame(minWidth: 36, minHeight: 44).accessibilityLabel("散布颜色")
                miniSlider("范围", value: $vm.scatterRadius, range: 8...300, unit: "px")
                miniSlider("大小", value: $vm.scatterSize, range: 16...300, unit: "px")
                Button("新散布层") { vm.startNewScatterLayer() }.buttonStyle(.bordered)
            }
        }
    }

    private func miniSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        HStack(spacing: 4) {
            let valueText = "\(Int(value.wrappedValue))\(unit)"
            Text(title).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            Slider(value: value, in: range).frame(width: 110)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
            Text(valueText).monospacedDigit().foregroundStyle(Theme.text)
                .frame(minWidth: 44, alignment: .leading).accessibilityHidden(true)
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
            field("控制点一 X", $x1) { v in onChange(Vec2(v, cp1.y), cp2) }
            field("控制点一 Y", $y1) { v in onChange(Vec2(cp1.x, v), cp2) }
            Text("cp2").font(.caption2).foregroundStyle(Theme.secondary)
            field("控制点二 X", $x2) { v in onChange(cp1, Vec2(v, cp2.y)) }
            field("控制点二 Y", $y2) { v in onChange(cp1, Vec2(cp2.x, v)) }
        }
        .onAppear(perform: syncFields)
        .onChange(of: cp1) { _, _ in syncFields() }
        .onChange(of: cp2) { _, _ in syncFields() }
    }

    private func field(_ title: String, _ text: Binding<String>, _ apply: @escaping (Double) -> Void) -> some View {
        TextField("0", text: text)
            .textFieldStyle(.roundedBorder).frame(width: 56).font(.caption.monospacedDigit())
            .accessibilityLabel(title)
            .onSubmit {
                // Commit once. Running both onCommit and onSubmit produced two edits.
                guard let v = Double(text.wrappedValue.replacingOccurrences(of: ",", with: ".")), v.isFinite else {
                    syncFields()
                    return
                }
                let number = max(-1, min(2, v))
                text.wrappedValue = String(format: "%.2f", number)
                apply(number)
            }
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
            }.onEnded { _ in dragging = 0; syncFields() })
            ScrollView(.horizontal, showsIndicators: false) { numberFields }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([("Snappy", CubicBezier.snappy), ("Smooth", .smooth), ("Heavy", .heavy), ("Overshoot", .overshoot)], id: \.0) { name, preset in
                        Chip(text: name) { onChange(preset.cp1, preset.cp2) }
                    }
                }
            }
        }
    }

    private func pt(_ p: CGPoint) -> Vec2 { Vec2(Double(p.x / side), Double(1 - p.y / side)) }
}


struct CanvasSnapMenu: View {
    @EnvironmentObject var vm: AppModel

    var body: some View {
        Menu {
            Picker("画布吸附", selection: $vm.canvasSnap) {
                ForEach(CanvasSnap.Preset.allCases) { Text($0.title).tag($0) }
            }
            if vm.usePointGuide {
                if vm.canvasSnap.angleDegrees == nil {
                    Picker("节点吸附轴", selection: $vm.pointSnapAxis) {
                        ForEach(CanvasSnap.Axis.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.accessibilityIdentifier("canvas.snap.axis")
                } else { Text("角度以同段前一锚点或笔柄所属锚点为准；组合网格从该点起算。") }
                Text("拖动预览十字，松手应用。绑定和多平面节点写入当前帧，原稿不变。")
            }
            if vm.project.camera.multiplane?.enabled == true {
                Text("节点移动按成片像素吸附；图层对齐仍按平面坐标。")
            }
            if let id = vm.selection.layerID, vm.canvasSnap != .off {
                Button("对齐所选图层到画布…") {
                    do { try vm.alignLayersToCanvas([id],primary:id) }
                    catch { vm.showToast(error.localizedDescription,error:true) }
                }
                .accessibilityIdentifier("canvas.snap.layer")
            }
        } label: {
            Label(vm.canvasSnap.title, systemImage: "grid")
                .lineLimit(1)
        }
        .accessibilityLabel("画布吸附：" + vm.canvasSnap.title)
        .accessibilityIdentifier("canvas.snap")
    }
}
