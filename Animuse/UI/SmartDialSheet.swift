import SwiftUI
import UIKit

private extension SmartProperty {
    var dialTitle: String {
        switch self {
        case .boneRotation: return "骨骼 · 旋转"
        case .boneX: return "骨骼 · X"
        case .boneY: return "骨骼 · Y"
        case .boneScaleX: return "骨骼 · 水平缩放"
        case .boneScaleY: return "骨骼 · 垂直缩放"
        case .layerX: return "图层 · X"
        case .layerY: return "图层 · Y"
        case .layerRotation: return "图层 · 旋转"
        case .layerScaleX: return "图层 · 水平缩放"
        case .layerScaleY: return "图层 · 垂直缩放"
        case .layerOpacity: return "图层 · 不透明度"
        case .layerSwitch: return "图层 · 切图序号"
        case .layerVisibility: return "图层 · 显隐开关"
        case .cameraX: return "相机 · X"
        case .cameraY: return "相机 · Y"
        case .cameraZoom: return "相机 · 变焦"
        default:
            if let optic { return "相机 · " + optic.title }
            if let effectTitle { return "图层效果 · " + effectTitle }
            return "画稿 · " + (paintTitle ?? rawValue)
        }
    }
}

struct SmartDialSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var driver: UUID?
    @State private var layer: UUID?
    @State private var driven: UUID?
    @State private var angle: Double = 45
    @State private var preview: Double = 0
    @State private var editingShape = true
    @State private var strength: Double = 1
    @State private var property: SmartProperty = .layerRotation
    @State private var paintShape: Int?
    @State private var paintStop: Int?
    @State private var delta: Double = 0
    @State private var easing: Easing = .linear
    @State private var board: SmartSculpt?
    @State private var epoch = UUID()
    @State private var revision = 0
    @State private var showAction = false
    @State private var changed = false
    @State private var confirmDiscard = false
    @State private var status = ""

    private var available: [Bone] {
        let inactive = RigActivation(vm.project, at: vm.currentTime).inactive
        let owned = Set(vm.project.linkedSceneList.flatMap { $0.bones.values })
        return vm.project.orderedBones.filter {
            !owned.contains($0.id) && !inactive.contains($0.id) && !$0.tags.contains("local-rig:anchor")
        }
    }
    private var layers: [Layer] {
        let linked = Set(vm.project.linkedSceneList.flatMap { $0.layers.values })
        return vm.project.layers.filter { l in
            guard !linked.contains(l.id), l.jointPatch == nil, l.sourceSample == nil else { return false }
            if editingShape { return l.kind == .vector && l.art?.isEmpty == false }
            return property.canRecord(on:l) || l.smartChannels?.contains(where:{ $0.property == property }) == true
        }
    }
    private var target: UUID? { editingShape ? layer : property.isCamera ? nil : property.isBone ? driven : layer }
    private var shapeStops: [SmartShapeStop] {
        vm.project.layer(layer)?.smartShapes?.first { $0.driver == driver }?.stops ?? []
    }
    private var paintScope: SmartPaintScope? {
        guard property.isPaint, let paintShape else { return nil }
        return SmartPaintScope(shape:paintShape,stop:property.supportsColorStop ? paintStop : nil)
    }

    private var channelTrack: SmartChannelTrack? {
        let tracks: [SmartChannelTrack]?
        if property.isCamera { tracks = vm.project.camera.smartChannels }
        else if property.isBone { tracks = vm.project.bone(driven)?.smartChannels }
        else { tracks = vm.project.layer(layer)?.smartChannels }
        return tracks?.first { $0.driver == driver && $0.property == property && $0.scope == paintScope }
    }
    private var channelStops: [SmartChannelStop] { channelTrack?.stops ?? [] }
    private var looping: Bool { !editingShape && channelTrack?.fullTurn == true }
    private var angleShortcuts: [Double] {
        var common: [Double] = [-90,-45,45,90]
        if !editingShape && property.supportsFullTurn { common += [-180,180] }
        return Array(Set(recorded + common)).sorted()
    }
    private var recorded: [Double] { editingShape ? shapeStops.map(\.angle) : channelStops.map(\.angle) }
    private func degrees(_ x: Double) -> String { String(format: "%+.2f°", x) }
    private var gateConflict: Bool {
        guard !editingShape, property == .layerVisibility, let driver else { return false }
        return vm.project.layer(layer)?.smartChannels?.contains {
            $0.property == .layerVisibility && $0.driver != driver
        } == true
    }
    private var canSave: Bool {
        driver != nil && !gateConflict && (0.01...180).contains(abs(angle)) &&
        (editingShape ? board != nil : (property.isCamera || target != nil)) &&
        (editingShape || !property.isCamera ||
            (property.optic?.issue(vm.project.camera.multiplane) == nil && property.accepts(delta,layer:nil))) &&
        (editingShape || !property.isPaint || (vm.project.layer(layer).map { property.canRecord(on:$0,scope:paintScope) && property.accepts(delta,layer:$0) } ?? false))
    }

    var body: some View {
        NavigationStack {
            Form {
                if !vm.project.actionList.isEmpty {
                    Button { showAction = true } label: {
                        Label("从动作库录制拨杆", systemImage:"dial.medium")
                    }.disabled(changed).accessibilityIdentifier("smartDial.action")
                }
                routing.disabled(changed)
                if driver != nil {
                    endpoint
                    if editingShape { sculpt } else { channel; fullTurnControls }
                    actions
                    transport
                } else { Text("请先在本地建立一根控制骨。") }
            }
            .navigationTitle("双向智能拨杆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { if changed { confirmDiscard = true } else { dismiss() } }
                }
            }
            .sheet(isPresented:$showAction) {
                SmartActionRecorder(drivers:available, initial:driver, epoch:epoch, revision:revision) { take in
                    revision = vm.revision
                    driver = take.driver
                    editingShape = false
                    if let row = take.rows.first {
                        property = row.property
                        if row.property.isBone { driven = row.target } else { layer = row.target }
                        angle = row.stops.max(by:{ abs($0.angle) < abs($1.angle) })?.angle ?? 45
                    }
                    loadEndpoint()
                    status = take.summary
                }
            }
            .interactiveDismissDisabled(changed)
            .confirmationDialog("放弃尚未录制的修形？", isPresented: $confirmDiscard) {
                Button("放弃并关闭", role: .destructive) { dismiss() }
            }
            .onAppear {
                epoch = vm.documentEpoch; revision = vm.revision
                driver = available.first(where: { $0.id == vm.selectedBone?.id })?.id ?? available.first?.id
                if layers.isEmpty { editingShape = false }
                layer = vm.selectedLayer?.id
                resetTargets()
            }
        }
    }

    @ViewBuilder private var routing: some View {
        Section {
            Picker("驱动骨", selection: Binding(get: { driver }, set: { driver = $0; resetTargets() })) {
                Text("请选择").tag(UUID?.none)
                ForEach(available) { b in Text(b.name).tag(Optional(b.id)) }
            }
            Picker("录制内容", selection: Binding(get: { editingShape }, set: { editingShape = $0; resetTargets() })) {
                Text("节点修形").tag(true)
                Text("属性联动").tag(false)
            }.pickerStyle(.segmented).accessibilityIdentifier("smartDial.mode")
            if !editingShape {
                Picker("属性", selection: Binding(get: { property }, set: { property = $0; resetTargets() })) {
                    ForEach(SmartProperty.allCases, id: \.self) { p in Text(p.dialTitle).tag(p) }
                }.accessibilityIdentifier("smartDial.property")
            }
            if !editingShape && property.isBone {
                Picker("目标骨骼", selection: Binding(get: { driven }, set: { driven = $0; loadEndpoint() })) {
                    Text("请选择").tag(UUID?.none)
                    ForEach(available.filter { $0.id != driver }) { b in Text(b.name).tag(Optional(b.id)) }
                }
            } else if editingShape || !property.isCamera {
                Picker("目标图层", selection: Binding(get: { layer }, set: { layer = $0; paintShape = nil; paintStop = nil; loadEndpoint() })) {
                    Text("请选择").tag(UUID?.none)
                    ForEach(layers) { l in Text(l.name).tag(Optional(l.id)) }
                }
                if !editingShape && property.isPaint, let l = vm.project.layer(layer) {
                    paintAddress(l)
                }
            }
        } footer: { Text("每个角度独立录制。负角和正角分别求值；0° 保留原姿。") }
    }

    /// Keep the simple chat surface unchanged. These two controls appear
    /// only when inspecting a paint dial on a particular vector drawing.
    @ViewBuilder private func paintAddress(_ l:Layer) -> some View {
        if let art = l.art {
            Picker("原稿范围", selection:Binding(get:{ paintShape },set:{ paintShape = $0; paintStop = nil; loadEndpoint() })) {
                Text("整层").tag(Int?.none)
                ForEach(0..<min(16384,art.shapes.count),id:\.self) { i in
                    Text("形状\(i)").tag(Optional(i))
                }
            }.accessibilityIdentifier("smartDial.shapeScope")
            if let i = paintShape, property.supportsColorStop, art.shapes.indices.contains(i) {
                let count = min(32,art.shapes[i].dialStopCount)
                let saved = (l.smartChannels ?? []).compactMap { item -> Int? in
                    item.driver == driver && item.property == property && item.scope?.shape == i ? item.scope?.stop : nil
                }
                if count > 0 || !saved.isEmpty {
                    Picker("渐变范围", selection:Binding(get:{ paintStop },set:{ paintStop = $0; loadEndpoint() })) {
                        Text("整个形状").tag(Int?.none)
                        ForEach(Set(0..<count).union(saved).sorted(),id:\.self) { index in
                            Text(index < count ? "色标\(index)" : "色标\(index) · 已暂停").tag(Optional(index))
                        }
                    }.accessibilityIdentifier("smartDial.stopScope")
                }
            }
        }
    }

    @ViewBuilder private var endpoint: some View {
        Section("录制角度") {
            HStack {
                Slider(value: Binding(get: { angle }, set: { angle = $0; loadEndpoint() }), in: -180...180, step: 1)
                    .accessibilityIdentifier("smartDial.angle")
                Text(degrees(angle)).font(.caption.monospacedDigit())
            }.disabled(changed)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(angleShortcuts, id: \.self) { a in
                        Button(degrees(a)) { angle = a; loadEndpoint() }.buttonStyle(.bordered)
                            .tint(recorded.contains(a) ? Color.orange : Color.blue)
                    }
                }
            }.disabled(changed)
            if editingShape || property != .layerVisibility {
                Picker("进入此角度的缓动", selection: $easing) {
                    ForEach(Easing.allCases.filter { $0 != .bezier || easing == .bezier }, id: \.self) { e in
                        Text(e.displayName).tag(e)
                    }
                }
            }
        }
    }

    @ViewBuilder private var sculpt: some View {
        Section {
            if let board {
                SmartPointBoard(board: board) { ref, position in
                    do { try self.board?.move(ref, to: position); changed = true; status = "" }
                    catch { status = error.localizedDescription }
                }
                .frame(height: 242)
                .accessibilityIdentifier("smartDial.sculpt")
                let sources = vm.project.layers.filter {
                    $0.kind == .vector && $0.art?.pointTopology == board.base.pointTopology &&
                    ($0.id != layer || $0.hasPointKeys)
                }
                if !sources.isEmpty {
                    Menu("取当前帧的局部形状…") {
                        ForEach(sources) { source in
                            Button(source.name) {
                                do { try self.board?.copy(source, time: vm.currentTime); changed = true; status = "" }
                                catch { status = error.localizedDescription }
                            }
                        }
                    }
                }
                HStack {
                    Text("强度")
                    Slider(value: $strength, in: 0...2, step: 0.01)
                    Text(String(format: "%.0f%%", strength * 100)).font(.caption.monospacedDigit())
                }
            } else { Text("请选择不超过 4096 个节点和控制柄的矢量层。") }
        } footer: {
            Text("拖蓝色锚点和金色控制柄，也可从同拓扑图层取形。这里编辑原始修形，强度只在合成时生效。取形保留原节点动画，播放时两者会叠加。")
        }
    }

    @ViewBuilder private var channel: some View {
        Section {
            if property == .layerVisibility {
                Picker("到达此角度", selection:$delta) {
                    Text("隐藏").tag(0.0)
                    Text("跟随原显隐").tag(1.0)
                }.pickerStyle(.segmented).accessibilityIdentifier("smartDial.visibility")
            } else {
                HStack {
                    Text("相对偏移")
                    TextField("偏移", value: $delta, format: .number)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("smartDial.delta")
                    Button("±") { delta = -delta }.buttonStyle(.bordered)
                }
            }
        } footer: {
            if property != .layerVisibility, let curve = channelStops.first(where: { abs($0.angle - angle) <= 1e-7 })?.incoming {
                Text(curve.hold ? "此档按原动作保持到切点，不插入中间画稿。" : "此档包含源曲线；修改缓动会重设此段曲线。")
            }
            if property == .layerVisibility {
                Text("从零度向任一侧拨过档位即切换，保持到同侧下一档。跟随原显隐不会打开已隐藏的图层或改动透明度。")
                if gateConflict { Text(SmartDialError.gateDriver.localizedDescription).foregroundStyle(.orange) }
            } else if let optic = property.optic {
                Text(optic.hint + "与镜头键及其他拨杆叠加，不改原关键帧。")
                if let reason = optic.issue(vm.project.camera.multiplane) {
                    Text(reason.localizedDescription + "当前模式不使用该通道；可删除已录制档位。").foregroundStyle(.orange)
                } else if !canSave { Text("请检查增量和录制角度。") }
                if property == .cameraFocalMM || property == .cameraSensorMM {
                    Text("仅改变摄影景深标定，取景宽度请调「水平视角」。")
                }
                if vm.project.layers.contains(where:{ $0.meshStage?.projectRadius != nil }) {
                    Text("工程镜头网格采用已烘焙画面，修改拨杆后请重采样。")
                }
            } else if property.isPaint {
                Text("形状及色标编号从 0 开始，按原稿顺序选择。各范围先叠加再限幅，不改共享样式。红绿蓝 ±255；透明增益 ±1（−0.5 将原不透明度减半）；线宽 ±512，保留零压笔尖；渐变横纵移 ±4 倍图形宽高，旋转 ±3600°，缩放 −0.99 至 9。")
                if !canSave { Text("请检查增量及角度，确认这一层已有对应的填色、轮廓或渐变。") }
            } else {
                Text("在原动画上相加。位移用画布单位，旋转用度，缩放与变焦 +0.2 表示增加 20 个百分点。透明度 −0.3 表示降低 30 个百分点，切图用整数偏移。")
            }
        }
    }

    @ViewBuilder private var fullTurnControls: some View {
        if property.supportsFullTurn, let track = channelTrack, let layer, let driver {
            Section {
                Button(track.fullTurn ? "关闭整圈" : "开启整圈") {
                    let enable = !track.fullTurn
                    commit(enable ? "开启整圈" : "关闭整圈") { project in
                        try project.setSmartFullTurn(target:layer,driver:driver,property:property,enabled:enable)
                    }
                }
                .disabled(changed || (!track.fullTurn && !track.canLoop(on:vm.project.layer(layer))))
                .accessibilityIdentifier("smartDial.fullTurn")
            } footer: {
                Text(track.fullTurn
                    ? "270° 读取 −90°，每圈回到原姿。仅此通道循环；关闭不删键。整圈不能写入 .moho。"
                    : "录制增量相同的 −180° 与 +180°，至少一档非零。仅普通矢量、图片、文字层；只用线性或普通缓动。")
            }
        }
    }

    @ViewBuilder private var actions: some View {
        Section {
            Button(recorded.contains(angle) ? "更新当前角度" : "录制当前角度") { store() }
                .disabled(!canSave)
                .accessibilityIdentifier("smartDial.save")
            if changed { Button("重载已保存的姿态") { loadEndpoint() } }
            if recorded.contains(angle) {
                Button("删除此角度", role: .destructive) { remove() }.disabled(changed)
            }
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private var transport: some View {
        Section {
            HStack {
                Button { vm.stepFrames(-1) } label: { Image(systemName: "backward.frame") }
                Spacer(); Text(vm.frameLabel).monospacedDigit(); Spacer()
                Button { vm.stepFrames(1) } label: { Image(systemName: "forward.frame") }
            }.buttonStyle(.borderless)
            HStack {
                Slider(value: $preview, in: looping ? (-3600...3600) : (-180...180), step: 1)
                Text(degrees(preview)).font(.caption.monospacedDigit())
            }
            if looping, let driver, let track = channelTrack {
                HStack {
                    Button("−360°") { preview = max(-3600, preview - 360) }
                    Text("采样角 " + degrees(track.sampleAngle(preview)))
                        .font(.caption.monospacedDigit()).frame(maxWidth:.infinity)
                    Button("+360°") { preview = min(3600, preview + 360) }
                }.buttonStyle(.borderless)
                SmartActionImage(project:vm.project,driver:driver,time:vm.currentTime,angle:preview)
                    .id(revision)
                    .accessibilityIdentifier("smartDial.fullTurnPreview")
            } else if editingShape, let art = mixedShape {
                SmartDialDrawing(art: art, bounds: board?.base.bounds ?? art.bounds).frame(height: 140)
            } else if !editingShape && property.isCamera, let driver, canSave {
                SmartActionImage(project:vm.project, driver:driver, time:vm.currentTime, angle:preview,
                                 proposal:.init(property:property, angle:angle, delta:delta, easing:easing, revision:revision))
                    .accessibilityIdentifier("smartDial.cameraPreview")
            } else if !editingShape && property == .layerVisibility, let driver, let layer, canSave {
                SmartActionImage(project:vm.project, driver:driver, time:vm.currentTime, angle:preview,
                                 proposal:.init(property:property, angle:angle, delta:delta, easing:.linear,
                                                revision:revision, target:layer))
                    .accessibilityIdentifier("smartDial.visibilityPreview")
            } else if !editingShape && property.isPaint, let art = trialPaint {
                SmartDialDrawing(art:art,bounds:art.bounds).frame(height:140)
                    .accessibilityIdentifier("smartDial.paintPreview")
                Text("局部试色包含当前输入的档位，录制后才会保存。").font(.caption)
            }
            HStack {
                Button("归零") { preview = 0 }
                Button("载入录制角") { preview = angle }
                Spacer()
                Button("写旋转键") {
                    guard let driver else { return }
                    commit("写入拨杆旋转键") { project in
                        try project.keySmartDriver(driver: driver, angle: preview, time: vm.currentTime, easing: easing)
                    }
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("smartDial.key")
            }.buttonStyle(.borderless)
        } header: { Text("试拨与动画") }
        footer: {
            if looping {
                Text("试演只用已录制档位。写入完整旋转角会影响同一驱动骨的其他通道，但不会把它们改成循环。")
            } else if !editingShape && property == .layerVisibility {
                Text("预演包含当前输入的显隐档位。先录制档位，再写驱动骨旋转键。其他图层与时间线仍可遮挡此层。")
            } else if !editingShape && property.isCamera {
                Text("镜头试演包含当前输入的档位、其他拨杆及已有动画。先录制档位，再写旋转键；写键本身不会录制该档。")
            } else {
                Text("试拨显示已录制的局部修形，叠加当前帧其他驱动，不含蒙皮及镜头。写旋转键后回画布查看完整场景。")
            }
        }
        .disabled(changed)
    }

    private var trialPaint:VectorArt? {
        guard let driver, let layer else { return nil }
        var trial = vm.project
        if canSave {
            guard (try? trial.setSmartChannel(target:layer,driver:driver,property:property,angle:angle,delta:delta,easing:easing,scope:paintScope)) != nil else { return nil }
        }
        guard let source = trial.layer(layer), let art = source.vectorArt(at:vm.currentTime) else { return nil }
        var rotations = vm.pose.dialRotations
        rotations[driver] = preview
        let paint = SmartPaint(source,rotations)
        guard let slots = try? paint.widths(art).drawingSlots(at:vm.currentTime,rest:source.art,projectRate:trial.frameRate) else { return nil }
        let graded = paint.grade(slots.art,pens:slots.inkSlots.union(slots.liquidPenSlots), sources:slots.paintSources)
        return VectorArt.DrawingSlots(art:graded,order:slots.order).painted
    }

    private var mixedShape: VectorArt? {
        guard let driver, let l = vm.project.layer(layer), let art = l.vectorArt(at: vm.currentTime) else { return nil }
        var rotations = vm.pose.dialRotations
        rotations[driver] = preview
        let offsets = l.smartOffsets(in: art, rotations: rotations)
        return art.replacingPositions(PointEditing.points(in: art).map { $0.position + (offsets[$0.ref] ?? .zero) })
    }

    private func resetTargets() {
        paintShape = nil; paintStop = nil
        if !layers.contains(where: { $0.id == layer }) { layer = layers.first?.id }
        driven = available.first(where: { $0.id != driver })?.id
        loadEndpoint()
    }

    private func loadEndpoint() {
        changed = false; status = ""; preview = angle
        if editingShape, let target = vm.project.layer(layer) {
            let stop = shapeStops.first { abs($0.angle - angle) <= 1e-7 }
            board = try? SmartSculpt(layer: target, stop: stop)
            strength = stop?.strength ?? 1
            easing = stop?.easing ?? .linear
        } else {
            board = nil
            let stop = channelStops.first { abs($0.angle - angle) <= 1e-7 }
            delta = stop?.delta ?? 0; easing = stop?.easing ?? .linear
        }
    }

    private func store() {
        guard let driver else { return }
        commit("录制智能骨骼") { project in
            if editingShape {
                guard let layer, let board else { throw SmartDialError.topology }
                try project.setSmartShape(layerID: layer, driver: driver, angle: angle, shape: board.shape,
                                          strength: strength, easing: easing)
            } else {
                try project.setSmartChannel(target: target, driver: driver, property: property, angle: angle,
                                            delta: delta, easing: easing, scope: paintScope)
            }
        }
    }

    private func remove() {
        guard let driver else { return }
        commit("移除智能骨骼姿态") { project in
            if editingShape, let layer { try project.removeSmartShape(layerID: layer, driver: driver, angle: angle) }
            else { try project.removeSmartChannel(target: target, driver: driver, property: property, angle: angle, scope: paintScope) }
        }
    }

    private func commit(_ title: String, _ update: (inout Project) throws -> Void) {
        do {
            try vm.commitSmartDial(title, epoch: epoch, revision: revision, update)
            revision = vm.revision
            loadEndpoint(); status = title + " · 已保存"
        } catch { status = error.localizedDescription }
    }
}

private struct SmartDialDrawing: View {
    let art: VectorArt
    let bounds: Rect
    var body: some View {
        Canvas { context, size in
            let k = 0.72 * min(size.width / max(1, bounds.width), size.height / max(1, bounds.height))
            let shift = Vec2(size.width / 2, size.height / 2) - bounds.center * k
            context.withCGContext { cg in
                cg.saveGState(); cg.translateBy(x: shift.x, y: shift.y); cg.scaleBy(x: k, y: k)
                for shape in art.shapes { VectorRasterizer.draw(shape, in: cg) }
                cg.restoreGState()
            }
        }.background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 14))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct SmartPointBoard: View {
    let board: SmartSculpt
    let move: (PointRef, Vec2) -> Void
    @State private var drag: ArtPoint?
    var body: some View {
        GeometryReader { geometry in
            let box = board.base.bounds
            let size = geometry.size
            let k = 0.72 * min(size.width / max(1, box.width), size.height / max(1, box.height))
            let shift = Vec2(size.width / 2, size.height / 2) - box.center * k
            let points = PointEditing.points(in: board.shape)
            SmartDialDrawing(art: board.shape, bounds: box)
                .overlay {
                    Canvas { context, _ in
                        for point in points {
                            let p = point.position * k + shift
                            let r = point.ref.role == .anchor ? 5.5 : 3.5
                            let dot = Path(ellipseIn: CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r))
                            let color: Color = point.ref.role == .anchor ? .blue : .orange
                            context.fill(dot, with: .color(color))
                            context.stroke(dot, with: .color(.white), lineWidth: 1.2)
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                    guard k > 0 else { return }
                    let start = (Vec2(event.startLocation.x,event.startLocation.y) - shift) / k
                    let closest = drag ?? points.min { $0.position.distance(to: start) < $1.position.distance(to: start) }
                    guard let closest, closest.position.distance(to: start)*k < 23 else { return }
                    drag = closest
                    let diff = Vec2(event.translation.width, event.translation.height) / k
                    if diff.length > 1e-7 { move(closest.ref, closest.position + diff) }
                }.onEnded { _ in drag = nil })
        }
    }
}

/// The trial angle exists only on a disposable copy. The committed project
/// contains the exact reviewed stops and never inherits the trial key.
private struct SmartActionRecorder: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let drivers:[Bone]
    let initial:UUID?
    let epoch:UUID
    let revision:Int
    let finish:(SmartActionTake) -> Void
    @State private var clip:UUID?
    @State private var useNew = true
    @State private var name = ""
    @State private var driver:UUID?
    @State private var end = 60.0
    @State private var fraction = 1.0
    @State private var trial:Trial?
    @State private var message = ""
    private struct Trial {
        let project:Project
        let take:SmartActionTake
        let time:Double
        let end:Double
    }
    private var stale:Bool { vm.documentEpoch != epoch || vm.revision != revision }
    var body: some View {
        NavigationStack {
            Form {
                if stale { Text("工程已更改。请取消并重新打开拨杆。").foregroundStyle(.red) }
                if let trial {
                    result(trial)
                } else { setup }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("录制智能拨杆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                if let trial {
                    ToolbarItem(placement:.confirmationAction) {
                        Button("录制") { apply(trial) }.disabled(stale).accessibilityIdentifier("smartTake.commit")
                    }
                }
            }
            .onAppear {
                if clip == nil {
                    clip = vm.project.actionList.first?.id
                    driver = initial ?? drivers.first?.id
                }
            }
        }
    }
    @ViewBuilder private var setup:some View {
        Section {
            Picker("动作源",selection:$clip) {
                ForEach(vm.project.actionList) { item in
                    Text(item.name).tag(Optional(item.id))
                }
            }
            if !drivers.isEmpty {
                Picker("控制骨",selection:$useNew) {
                    Text("新建拨杆").tag(true)
                    Text("沿用骨骼").tag(false)
                }.pickerStyle(.segmented)
            }
            if useNew {
                TextField("新拨杆名称",text:$name).accessibilityIdentifier("smartTake.name")
            } else {
                Picker("选择驱动",selection:$driver) {
                    ForEach(drivers) { b in Text(b.name).tag(Optional(b.id)) }
                }
            }
            HStack {
                Text("末帧角度")
                TextField("度",value:$end,format:.number).multilineTextAlignment(.trailing)
                Button("±") { end = -end }.buttonStyle(.bordered)
            }
            Slider(value:$end,in:-180...180,step:1).accessibilityLabel("录制末帧角度")
            Button("试拨并核对变化轨") { prepare() }
                .disabled(stale || clip == nil || (useNew ? name.isEmpty : driver == nil))
                .accessibilityIdentifier("smartTake.preview")
        } footer: {
            Text("动作起点作零增量，末帧映射到指定角度。保留原动作和主线动画，另录可编辑的相对变化；不会自动消除画面中原有的动作。正负方向可分别录制，不覆盖已有同向档位。")
        }
    }
    @ViewBuilder private func result(_ trial:Trial) -> some View {
        let angle = trial.end * fraction
        Section {
            SmartActionImage(project:trial.project, driver:trial.take.driver, time:trial.time, angle:angle)
            HStack {
                Slider(value:$fraction, in:0...1).accessibilityLabel("试拨动作")
                Text(String(format:"%+.2f°",angle)).font(.caption.monospacedDigit())
            }
            Button("调整录制设置") { self.trial = nil; message = "" }
        } header: { Text(trial.project.bone(trial.take.driver)?.name ?? "拨杆") }
        footer: { Text("试拨只影响预演，录制后不会自动写入旋转键。可回到拨杆面板打键。") }
        Section {
            ForEach(trial.take.rows.indices,id:\.self) { index in
                let row = trial.take.rows[index]
                LabeledContent(row.name + " · " + row.property.dialTitle) {
                    Text(String(format:"%+.3f",row.delta(at:angle))).monospacedDigit()
                }.font(.caption)
            }
        } header: { Text(trial.take.summary) }
    }
    private func prepare() {
        do {
            guard !stale, let clip else { return }
            let mode: SmartActionTake.Driver
            if useNew { mode = .create(name) }
            else if let driver { mode = .existing(driver) }
            else { return }
            var project = vm.project
            let take = try project.recordSmartAction(clip,on:mode,angle:end)
            try ProjectFile.validate(project)
            trial = Trial(project:project,take:take,time:vm.currentTime,end:end)
            fraction = 1; message = ""
        } catch { message = error.localizedDescription }
    }
    private func apply(_ trial:Trial) {
        do {
            try vm.commitSmartDial("录制智能拨杆",epoch:epoch,revision:revision) { $0 = trial.project }
            finish(trial.take); dismiss()
        } catch { message = error.localizedDescription }
    }
}

private struct SmartActionImage: View {
    let project:Project
    let driver:UUID
    let time:Double
    let angle:Double
    struct DialProposal: Equatable {
        let property:SmartProperty
        let angle:Double
        let delta:Double
        let easing:Easing
        let revision:Int
        var target:UUID? = nil
    }
    private struct Sample: Equatable {
        let driver:UUID
        let time:Double
        let angle:Double
        let proposal:DialProposal?
    }
    var proposal:DialProposal? = nil
    @State private var meter = ""
    @State private var painter = ReviewPainter()
    @State private var frame:UIImage?
    @State private var problem = ""
    var body:some View {
        ZStack {
            Checkerboard()
            if let frame { Image(uiImage:frame).resizable().scaledToFit().accessibilityLabel("拨杆试演") }
            else if !problem.isEmpty { Text(problem).padding().background(.regularMaterial) }
            else { ProgressView() }
        }
        .frame(height:210)
        .clipShape(RoundedRectangle(cornerRadius:12))
        .overlay(alignment:.bottomLeading) {
            if frame != nil && !meter.isEmpty {
                Text(meter).font(.caption.monospacedDigit()).padding(6).background(.regularMaterial,in:Capsule()).padding(6)
            }
        }
        .task(id:Sample(driver:driver,time:time,angle:angle,proposal:proposal)) {
            frame = nil; problem = ""; meter = ""
            do {
                try await Task.sleep(nanoseconds:100_000_000)
                var trial = project
                if let proposal {
                    try trial.setSmartChannel(target:proposal.target,driver:driver,property:proposal.property,
                                              angle:proposal.angle,delta:proposal.delta,easing:proposal.easing)
                }
                try trial.keySmartDriver(driver:driver,angle:angle,time:time)
                if !project.liveRigReferences.isEmpty {
                    trial = try trial.reconcilingLiveRigEdit(from:project)
                }
                if let optic = proposal?.property.optic,
                   let lens = Pose(project:trial,time:time).depthPlanes?.resolvedLens,
                   let v = optic.value(in:lens,at:time) {
                    meter = optic.title + String(format:" %.3g",v) + optic.unit
                }
                let pixels = await painter.image(trial,at:time)
                guard !Task.isCancelled else { return }
                frame = pixels.flatMap { UIImage(data:$0) }
                if frame == nil { problem = "无法预演这一帧。请检查控制骨和素材。" }
            } catch is CancellationError { return }
            catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }
}
