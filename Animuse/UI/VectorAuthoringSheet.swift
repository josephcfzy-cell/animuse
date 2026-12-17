import SwiftUI

/// All input and overlays use *source* coordinates, prior to the layer's
/// skin, displacement and camera. The viewport does not jump during a drag.
struct VectorAuthoringSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID:UUID
    let mesh:Bool
    init(layerID:UUID, mesh:Bool = false) { self.layerID = layerID; self.mesh = mesh }

    enum Mode:String, CaseIterable {
        case morph = "轮廓补间", weld = "焊接笔画"
        case junction = "联动锚点", release = "解除锚点联动", visibility = "锚点显隐"
        case move = "位置", curve = "曲率", split = "细分", erase = "删点", magnet = "磁笔"
    }
    private struct Proposal {
        let operation:VectorAuthoring.Operation
        let epoch:UUID
        let revision:Int
        let time:Double
        let shape:Int
        let keyed:Bool
        let after:Layer
    }
    @State private var proposal:Proposal?
    @State private var mode = Mode.move
    @State private var shape = 0
    @State private var command = 0
    @State private var role = PointRef.Role.anchor
    @State private var link = VectorAuthoring.Link.free
    @State private var keyed = false
    @State private var x = ""
    @State private var y = ""
    @State private var amount = 0.5
    @State private var split = 0.5
    @State private var samples:[Vec2] = []
    @State private var radius = 40.0
    @State private var strength = 0.8
    @State private var falloff = VectorAuthoring.Falloff.smooth
    @State private var restore = false
    @State private var restrictBrush = false
    @State private var brushAnchors = Set<Int>()
    @State private var message = ""
    @State private var dragging:PointRef?
    @State private var confirmDelete = false
    @State private var reference:UUID?
    @State private var otherShape = 0
    @State private var otherCommand = 0
    @State private var direction = VectorAuthoring.Direction.auto
    @State private var seam = 0
    @State private var ends = VectorAuthoring.Ends.endStart
    @State private var tolerance = 8.0
    @State private var previewTime = 0.0

    private var layer:Layer? { vm.project.layer(layerID) }
    private var current:VectorArt? { layer?.vectorArt(at:vm.currentTime,samplingPaint:false) }
    private var topology:Bool {
        [.split,.erase,.weld,.junction,.release,.visibility].contains(mode)
    }
    private var pairs:Bool { mode == .morph || mode == .weld || mode == .junction }
    private var pointHidden:Bool {
        guard let art = current, art.shapes.indices.contains(shape) else { return false }
        return art.shapes[shape].hiddenAnchors?.contains(command) == true
    }
    private var referenceLayer:Layer? {
        if mode == .weld || mode == .junction { return layer }
        return mode == .morph ? vm.project.layer(reference) : nil
    }
    private var displayTime:Double { pairs && proposal != nil ? previewTime : vm.currentTime }
    private var resultIndex:Int { mode == .weld ? min(shape,otherShape) : shape }
    private var selection:PointRef { .init(shape:shape,command:command,role:role) }

    var body: some View {
        NavigationStack {
            Form {
                if let layer, let art = current, !mesh, art.shapes.indices.contains(shape) {
                    sourcePanel(art,layer)
                } else if mesh, let layer, let cage = layer.warpCage {
                    Section {
                        Text("\(layer.name) · \(vm.frameLabel)").lineLimit(1)
                        viewport(layer,bounds:cage.bounds)
                    } footer: {
                        Text("网格按局部坐标编辑，保留 UV 与骨骼绑定。检测到翻折时不会写入。")
                    }
                } else { Text("目标路径或网格已移除。") }
                if !mesh && mode != .magnet { editControls }
                if mode == .magnet || mesh { brushControls }
                Section {
                    HStack {
                        Button("预览") { prepare() }
                            .buttonStyle(.bordered).accessibilityIdentifier("vectorEdit.preview")
                        Spacer()
                        Button(mode == .erase ? "删除锚点…" : (mode == .weld ? "确认焊接…" : "写入工程")) {
                            if mode == .erase || mode == .weld { confirmDelete = true } else { commit() }
                        }.buttonStyle(.borderedProminent).disabled(proposal == nil)
                            .accessibilityIdentifier("vectorEdit.apply")
                    }
                    if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    Text("蓝色为原稿，绿色为预览。坐标位于骨骼、曲线变形和镜头之前。取消不会改变工程。")
                }
            }
            .navigationTitle(mesh ? "网格磁笔" : "精调路径")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } } }
            .confirmationDialog(mode == .weld ? "焊接并重建全部节点帧？" : "删除这个锚点并更新此层全部节点帧？",isPresented:$confirmDelete) {
                Button(mode == .weld ? "焊接笔画" : "删除锚点",role:.destructive) { commit() }
            }
        }
        .onAppear {
            if mesh { mode = .magnet }
            keyed = mesh || layer?.hasPointKeys == true || layer?.weightOverrides?.isEmpty == false || layer?.warpCage != nil
            resetPoint()
        }
        .onChange(of:vm.revision) { _,_ in resetPoint() }
        .onChange(of:vm.currentTime) { _,_ in resetPoint() }
        .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
    }

    @ViewBuilder private func sourcePanel(_ art:VectorArt,_ layer:Layer) -> some View {
        Section {
            if art.shapes.count > 1 {
                Picker("形状",selection:$shape) {
                    ForEach(art.shapes.indices,id:\.self) { n in Text("形状 \(n)").tag(n) }
                }.onChange(of:shape) { _,_ in resetPoint() }
            }
            Picker("工具",selection:$mode) {
                ForEach(Mode.allCases,id:\.self) { m in Text(m.rawValue).tag(m) }
            }.pickerStyle(.menu)
                .accessibilityIdentifier("vectorEdit.mode")
                .onChange(of:mode) { _,_ in
                    if mode != .move { role = .anchor }
                    if pairs { resetPair() }
                    if mode == .split, command == 0 { command = 1 }
                    if mode != .magnet { restore = false; restrictBrush = false; brushAnchors.removeAll() }
                    refreshPoint()
                }
            viewport(layer,bounds:pairs ? pairBounds(layer) : VectorArt.computeBounds([art.shapes[shape]]))
            if pairs, proposal != nil, vm.project.duration > 0 {
                HStack {
                    Text("试播")
                    Slider(value:$previewTime,in:0...vm.project.duration)
                        .accessibilityLabel("预览秒数").accessibilityIdentifier("vectorEdit.previewTime")
                    Text(number(previewTime) + " 秒").monospacedDigit()
                }
            }
            if (!pairs || mode == .junction) && mode != .magnet {
                let options = art.shapes[shape].commands
                Picker("路径命令",selection:Binding(get:{ command },set:{ val in
                    command = val
                    if !roles.contains(role) { role = .anchor }
                    refreshPoint()
                })) {
                    ForEach(options.indices,id:\.self) { i in
                        Text("#\(i)  \(label(options[i]))" + (art.shapes[shape].hiddenAnchors?.contains(i) == true ? " · 已隐藏" : "")).tag(i)
                    }
                }
            }
            if !pairs && !topology {
                Toggle("写入节点帧 · \(vm.frameLabel)",isOn:$keyed)
                    .disabled(layer.hasPointKeys || layer.weightOverrides?.isEmpty == false || layer.warpCage != nil || restore)
                    .onChange(of:keyed) { _,_ in clear() }
            }
        } footer: {
            if mode == .visibility || mode == .release {
                Text("按编号选择，包含已隐藏的锚点。此操作不改变成片画面。")
            } else if pairs {
                Text("蓝色为原路径，橙色为参考，绿色为结果。预览后拖动试播条检查各帧；不会移动工程播放头。")
            } else {
                Text(topology ? "增删会同步改变基准及所有节点帧的命令编号。细分按曲线参数 t，不是弧长。" :
                    (mode == .magnet ? "在上方路径内连续拖动。半径以路径局部像素计。" :
                     "锚点为圆，控制柄为方。可点选，位置模式可直接拖动。出柄属于这段的起点，入柄属于终点。"))
            }
        }
    }

    private func resetPair() {
        direction = .auto; seam = 0; ends = .endStart; otherCommand = 0
        if mode == .morph {
            reference = vm.project.layers.first(where:{ $0.kind == .vector && $0.id != layerID && $0.art?.isEmpty == false })?.id ?? layerID
            otherShape = reference == layerID && shape == 0 && (current?.shapes.count ?? 0) > 1 ? 1 : 0
        } else {
            otherShape = shape + 1 < (current?.shapes.count ?? 0) ? shape+1 : max(0,shape-1)
        }
    }

    private func pairBounds(_ layer:Layer) -> Rect {
        var paths = [VectorShape]()
        func append(_ candidate:Layer?,index:Int,time:Double) {
            guard let sample = candidate?.vectorArt(at:time,samplingPaint:false),
                  sample.shapes.indices.contains(index) else { return }
            paths.append(sample.shapes[index])
        }
        append(layer,index:shape,time:displayTime)
        append(referenceLayer,index:otherShape,time:mode == .morph ? vm.currentTime : displayTime)
        append(proposal?.after,index:resultIndex,time:displayTime)
        if mode == .junction { append(proposal?.after,index:otherShape,time:displayTime) }
        return paths.isEmpty ? layer.bounds : VectorArt.computeBounds(paths)
    }

    @ViewBuilder private var transferControls:some View {
        Picker("参考图层",selection:$reference) {
            ForEach(vm.project.layers.filter { $0.kind == .vector && $0.art?.isEmpty == false }) { l in
                Text(l.name + (l.id == layerID ? "（本层）" : "")).tag(Optional(l.id))
            }
        }.accessibilityIdentifier("vectorEdit.reference")
            .onChange(of:reference) { _,v in
                otherShape = v == layerID && shape == 0 && (current?.shapes.count ?? 0) > 1 ? 1 : 0
                seam = 0; clear()
            }
        if let art = referenceLayer?.art {
            Picker("参考形状",selection:$otherShape) {
                ForEach(art.shapes.indices,id:\.self) { i in Text("形状 \(i)").tag(i) }
            }.onChange(of:otherShape) { _,_ in seam = 0; clear() }
        }
        Picker("对应方向",selection:$direction) {
            ForEach(VectorAuthoring.Direction.allCases,id:\.self) { d in Text(d.title).tag(d) }
        }.pickerStyle(.segmented).onChange(of:direction) { _,_ in seam = 0; clear() }
        if direction != .auto {
            Stepper("闭合参考起点 #\(seam)",value:$seam,in:0...1364)
                .onChange(of:seam) { _,_ in clear() }
        }
        Text("在 \(vm.frameLabel) 写入参考形状此刻的局部轮廓，保留原样式，不改参考。按顺序匹配开闭一致的子路径；旧节点帧同步升为三次曲线并按需细分。开放路径及多子路径的起点请设为 0。")
            .font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder private var weldControls:some View {
        if let source = current {
            Picker("另一笔",selection:$otherShape) {
                ForEach(source.shapes.indices.filter { abs($0-shape) <= 1 },id:\.self) { i in
                    Text(i == shape ? "闭合自身" : "形状 \(i)").tag(i)
                }
            }.accessibilityIdentifier("vectorEdit.otherStroke")
                .onChange(of:otherShape) { _,_ in ends = .endStart; clear() }
        }
        if otherShape != shape {
            Picker("接合方向",selection:$ends) {
                ForEach(VectorAuthoring.Ends.allCases,id:\.self) { e in Text(e.title).tag(e) }
            }.onChange(of:ends) { _,_ in clear() }
        }
        Stepper("容差 \(Int(tolerance)) px",value:$tolerance,in:0...512,step:1)
            .onChange(of:tolerance) { _,_ in clear() }
        Text("同款不透明的开放描边在端点中点合为一笔；不支持填色。逐一检查基准和全部节点帧，任一超距都不会写入。合并后保留形状 \(resultIndex)，后续编号改变。")
            .font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder private var junctionControls:some View {
        if let art = current, art.shapes.indices.contains(shape) {
            if let id = art.shapes[shape].pointJunctions?[command] {
                let members = art.junctionMembers(id).map { "\($0.shape):\($0.command)" }.joined(separator:"、")
                Text("联动 J\(id) · " + members).font(.caption).foregroundStyle(.secondary)
            }
            if mode == .release {
                Text("仅分离所选一笔，不挪动坐标或删除帧。若组内只剩一笔，将同时移除该组。")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if art.shapes.count > 1 {
                Picker("接入形状",selection:$otherShape) {
                    ForEach(art.shapes.indices.filter { $0 != shape },id:\.self) { i in Text("形状 \(i)").tag(i) }
                }.accessibilityIdentifier("vectorEdit.branchShape")
                    .onChange(of:otherShape) { _,_ in otherCommand = 0; clear() }
                if art.shapes.indices.contains(otherShape) {
                    let options = art.shapes[otherShape].commands
                    Picker("接入锚点",selection:$otherCommand) {
                        ForEach(options.indices.filter { options[$0].endPoint != nil },id:\.self) { i in
                            Text("#\(i)  \(label(options[i]))").tag(i)
                        }
                    }.accessibilityIdentifier("vectorEdit.branchCommand")
                        .onChange(of:otherCommand) { _,_ in clear() }
                }
                Stepper("容差 \(Int(tolerance)) px",value:$tolerance,in:0...512,step:1)
                    .onChange(of:tolerance) { _,_ in clear() }
                Text("蓝点固定，橙点及其已有分支在基准和每个节点帧吸附到蓝点。选不同形状的开放路径，可选中段锚点。保留各笔颜色和切向；每组最多 32 笔。")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("请先添加另一条开放路径。")
            }
        }
    }

    private var roles:[PointRef.Role] {
        guard let art = current, art.shapes.indices.contains(shape),
              art.shapes[shape].commands.indices.contains(command) else { return [.anchor] }
        switch art.shapes[shape].commands[command] {
        case .cubic: return [.anchor,.controlIn,.controlOut]
        case .quad: return [.anchor,.controlIn]
        default: return [.anchor]
        }
    }
    private func label(_ c:PathCommand) -> String {
        switch c {
        case .move: return "M  起点"
        case .line: return "L  直线"
        case .quad: return "Q  二次"
        case .cubic: return "C  三次"
        case .close: return "Z  闭合"
        }
    }
    private func input(_ title:String,_ value:Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField(title,text:Binding(get:{ value.wrappedValue },set:{ value.wrappedValue = $0; clear() }))
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .monospacedDigit()
        }
    }
    @ViewBuilder private var editControls:some View {
        Section {
            switch mode {
            case .morph: transferControls
            case .weld: weldControls
            case .junction,.release: junctionControls
            case .visibility:
                Text(pointHidden ? "预览恢复这个锚点和所属手柄" : "预览隐藏这个锚点和所属手柄")
                    .accessibilityIdentifier("vectorEdit.visibility")
                Text("仅改变点工具的显示和触摸选取。填色、描边和节点动画保持原样。要藏描边，请在笔锋面板切换隐藏边。")
                    .font(.footnote).foregroundStyle(.secondary)
            case .move:
                Picker("部位",selection:Binding(get:{ role },set:{ role = $0; refreshPoint() })) {
                    ForEach(roles,id:\.self) { r in
                        Text(r == .anchor ? "锚点" : (r == .controlIn ? "入柄" : "出柄")).tag(r)
                    }
                }.pickerStyle(.segmented)
                if role != .anchor {
                    Picker("另一侧手柄",selection:$link) {
                        ForEach(VectorAuthoring.Link.allCases,id:\.self) { v in Text(v.title).tag(v) }
                    }.onChange(of:link) { _,_ in clear() }
                }
                input("X", $x); input("Y", $y)
            case .curve:
                HStack {
                    Button("折角") { amount = 0; prepare() }.buttonStyle(.bordered)
                    Slider(value:$amount,in:0...1,step:0.01)
                        .onChange(of:amount) { _,_ in prepare() }
                        .accessibilityLabel("节点曲率")
                    Text(number(amount)).monospacedDigit()
                    Button("圆滑") { amount = 0.5; prepare() }.buttonStyle(.bordered)
                }
                Text("相邻直线、二次曲线将等价升为三次，曲率通过控制柄写入形状帧。")
                    .font(.footnote).foregroundStyle(.secondary)
            case .split:
                HStack {
                    Text("t")
                    Slider(value:$split,in:0.001...0.999,step:0.001)
                        .onChange(of:split) { _,_ in prepare() }
                    Text(number(split)).monospacedDigit()
                }
            case .erase: Text("先预览新轮廓，再确认删除。").foregroundStyle(.secondary)
            case .magnet: EmptyView()
            }
        }
    }

    private var brushControls:some View {
        Section {
            if !mesh {
                Toggle("仅影响选中锚点",isOn:$restrictBrush)
                    .accessibilityIdentifier("vectorEdit.limitMagnet")
                    .onChange(of:restrictBrush) { _,_ in
                        brushAnchors.removeAll(); dragging = nil; clear(); samples = []
                    }
                if restrictBrush { magnetSelectionControls }
            }
            Picker("磁笔",selection:$restore) {
                Text("推动").tag(false); Text("恢复到第零帧").tag(true)
            }.pickerStyle(.segmented).onChange(of:restore) { _,v in
                if v { keyed = true }
                clear(); samples = []
            }
            Picker("衰减",selection:$falloff) {
                ForEach(VectorAuthoring.Falloff.allCases,id:\.self) { v in Text(v.title).tag(v) }
            }.onChange(of:falloff) { _,_ in clear() }
            HStack {
                Text("半径")
                Slider(value:$radius,in:1...max(512,radiusCap),step:1)
                    .onChange(of:radius) { _,_ in clear() }
                Text("\(Int(radius))").monospacedDigit()
            }
            HStack {
                Text("强度")
                Slider(value:$strength,in:0.01...1,step:0.01).onChange(of:strength) { _,_ in clear() }
                Text("\(Int((strength*100).rounded()))%").monospacedDigit()
            }
            Button("重画轨迹") { clear(); samples = [] }.disabled(samples.isEmpty)
        } footer: {
            Text("连续拖动预览。恢复使用已保存的第零帧，而不是静态底稿。")
        }
    }

    @ViewBuilder private var magnetSelectionControls:some View {
        if let art = current, art.shapes.indices.contains(shape) {
            let item = art.shapes[shape]
            let hidden = Set(item.hiddenAnchors ?? [])
            let choices = item.commands.indices.filter {
                item.commands[$0].endPoint != nil && !hidden.contains($0) && item.pointJunctions?[$0] == nil
            }
            HStack {
                Text("已选 \(brushAnchors.count)/\(VectorAuthoring.magnetLimit)")
                Spacer()
                Button("清除选择") { brushAnchors.removeAll(); clear() }
                    .buttonStyle(.borderless).disabled(brushAnchors.isEmpty)
            }
            ScrollView(.horizontal,showsIndicators:false) {
                LazyHStack {
                    ForEach(choices,id:\.self) { slot in
                        Button("#\(slot)") { toggleBrushAnchor(slot) }
                            .buttonStyle(.bordered)
                            .tint(brushAnchors.contains(slot) ? Theme.accent : Color.secondary)
                            .accessibilityValue(brushAnchors.contains(slot) ? "已选" : "未选")
                            .accessibilityIdentifier("vectorEdit.anchor.\(slot)")
                    }
                }
            }
            if !brushAnchors.isEmpty {
                Text(brushAnchors.sorted().map { "#\($0)" }.joined(separator:"、"))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text("轻点蓝点或编号选择，再拖动磁笔。只影响所选锚点与其控制柄，重复闭合点成对跟随。隐藏点和联动点不可选。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func toggleBrushAnchor(_ index:Int) {
        clear()
        guard let base = layer?.art, let art = current,
              let zero = layer?.vectorArt(at:0,samplingPaint:false),
              base.shapes.indices.contains(shape), art.shapes.indices.contains(shape),
              zero.shapes.indices.contains(shape) else { return }
        do {
            let pair = try VectorAuthoring.magnetSlots([index],base:base.shapes[shape],
                current:art.shapes[shape],zero:zero.shapes[shape])
            if !brushAnchors.isDisjoint(with:pair) { brushAnchors.subtract(pair) }
            else if brushAnchors.count < VectorAuthoring.magnetLimit { brushAnchors.insert(index) }
            else { throw VectorAuthoring.Problem.selection }
        } catch { message = error.localizedDescription }
    }

    private func pickBrushAnchor(at start:Vec2,scale:Double) {
        guard let art = current else { return }
        let hits = PointEditing.visiblePoints(in:art).filter {
            $0.ref.shape == shape && $0.ref.role == .anchor && $0.position.distance(to:start)*scale <= 18
        }.sorted { $0.position.distance(to:start) < $1.position.distance(to:start) }
        guard let hit = hits.first else { return }
        let tied = hits.prefix { abs(hit.position.distance(to:start)-$0.position.distance(to:start))*scale < 0.5 }
        if tied.count > 1 {
            // The repeated M/Z endpoint is one logical choice. Never guess
            // between genuinely coincident but independent anchors.
            let ids = Set(tied.map { $0.ref.command })
            guard let first = ids.min(), let base = layer?.art, let zero = layer?.vectorArt(at:0,samplingPaint:false),
                  base.shapes.indices.contains(shape), zero.shapes.indices.contains(shape),
                  let pair = try? VectorAuthoring.magnetSlots([first],base:base.shapes[shape],
                      current:art.shapes[shape],zero:zero.shapes[shape]), pair == ids else {
                clear(); message = "此处有重叠点，请直接点选下方的编号。"; return
            }
            toggleBrushAnchor(first)
            return
        }
        toggleBrushAnchor(hit.ref.command)
    }
    private var radiusCap:Double {
        let bounds = layer?.bounds ?? .zero
        return min(100_000,max(bounds.width,bounds.height).rounded(.up))
    }

    private func viewport(_ source:Layer,bounds:Rect) -> some View {
        GeometryReader { proxy in
            let w = Double(proxy.size.width), h = Double(proxy.size.height)
            let k = max(1e-6,min((w-42)/max(bounds.width,1),(h-42)/max(bounds.height,1)))
            let center = bounds.center
            let point:(Vec2) -> CGPoint = { p in
                CGPoint(x:(p.x-center.x)*k+w/2,y:(p.y-center.y)*k+h/2)
            }
            let local:(CGPoint) -> Vec2 = { p in
                Vec2((Double(p.x)-w/2)/k+center.x,(Double(p.y)-h/2)/k+center.y)
            }
            Canvas { context,_ in
                paint(source,in:&context,to:point,preview:false)
                if pairs, let reference = referenceLayer, mode == .morph || shape != otherShape {
                    paint(reference,in:&context,to:point,preview:false,guide:true)
                }
                if let pending = proposal {
                    paint(pending.after,in:&context,to:point,preview:true)
                    if mode == .junction { paint(pending.after,in:&context,to:point,preview:true,guide:true) }
                }
                if mode == .magnet, let cursor = samples.last {
                    let path = Path { p in
                        for (i,v) in samples.enumerated() {
                            if i == 0 { p.move(to:point(v)) } else { p.addLine(to:point(v)) }
                        }
                    }
                    let c = point(cursor), r = CGFloat(radius*k)
                    context.stroke(path,with:.color(.orange),lineWidth:1.4)
                    context.stroke(Path(ellipseIn:CGRect(x:c.x-r,y:c.y-r,width:2*r,height:2*r)),
                                   with:.color(.orange.opacity(0.8)),lineWidth:1)
                }
            }
            .background(Theme.card,in:RoundedRectangle(cornerRadius:12))
            .clipShape(RoundedRectangle(cornerRadius:12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { value in
                onDrag(value,local:local,k:k,finish:false)
            }.onEnded { value in
                onDrag(value,local:local,k:k,finish:true)
                dragging = nil
            })
        }
        .frame(height:236)
        .accessibilityLabel(mesh ? "网格磁笔预览" : "精调节点预览")
        .accessibilityIdentifier("vectorEdit.viewport")
    }

    private func paint(_ layer:Layer,in context:inout GraphicsContext,to map:(Vec2)->CGPoint,preview:Bool,guide:Bool = false) {
        let tint = preview ? Theme.green : (guide ? Color.orange : Theme.blue)
        if mesh, let cage = layer.warpCage, let frame = cage.sample(at:vm.currentTime) {
            let grid = Path { path in
                for (n,v) in cage.triangles.enumerated() {
                    let p = map(frame.controls[v])
                    if n%3 == 0 { path.move(to:p) } else { path.addLine(to:p) }
                    if n%3 == 2 { path.closeSubpath() }
                }
            }
            context.stroke(grid,with:.color(tint.opacity(0.8)),lineWidth:1)
            for v in frame.controls {
                let p = map(v)
                context.fill(Path(ellipseIn:CGRect(x:p.x-2.5,y:p.y-2.5,width:5,height:5)),with:.color(tint))
            }
            return
        }
        let index = guide ? otherShape : (preview ? resultIndex : shape)
        let clock = guide && mode == .morph ? vm.currentTime : displayTime
        guard let art = layer.vectorArt(at:clock,samplingPaint:false),
              art.shapes.indices.contains(index) else { return }
        let source = art.shapes[index].commands
        var outline = Path(), arms = Path()
        for cmd in source {
            switch cmd {
            case .move(let q): outline.move(to:map(q))
            case .line(let q): outline.addLine(to:map(q))
            case .quad(let c,let q):
                arms.move(to:map(q)); arms.addLine(to:map(c))
                outline.addQuadCurve(to:map(q),control:map(c))
            case .cubic(let a,let b,let q):
                if let p = outline.currentPoint { arms.move(to:p); arms.addLine(to:map(a)) }
                arms.move(to:map(q)); arms.addLine(to:map(b))
                outline.addCurve(to:map(q),control1:map(a),control2:map(b))
            case .close: outline.closeSubpath()
            }
        }
        context.stroke(outline,with:.color(tint),lineWidth:preview ? 2.4 : 1.4)
        if mode == .move || mode == .curve {
            context.stroke(arms,with:.color(tint.opacity(0.45)),lineWidth:1)
        }
        for pt in PointEditing.visiblePoints(in:art) where pt.ref.shape == index {
            let anchor = pt.ref.role == .anchor
            if !anchor && mode != .move && mode != .curve { continue }
            let active:Bool
            if mode == .magnet { active = restrictBrush && brushAnchors.contains(pt.ref.command) }
            else if mode == .junction { active = anchor && pt.ref.command == (guide ? otherCommand : command) }
            else { active = pt.ref == selection && !pairs }
            let p = map(pt.position), r:CGFloat = active ? 5 : (anchor ? 3.5 : 2.5)
            let box = CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2)
            context.fill(anchor ? Path(ellipseIn:box) : Path(box),
                         with:.color(active && !preview && mode != .junction ? Theme.accent : tint))
            if active, mode == .junction {
                context.stroke(Path(ellipseIn:box.insetBy(dx:-3,dy:-3)),with:.color(tint),lineWidth:1.5)
            }
        }
    }

    private func onDrag(_ value:DragGesture.Value, local:(CGPoint)->Vec2, k:Double, finish:Bool) {
        guard !pairs else { return }
        let start = local(value.startLocation), next = local(value.location)
        if mode == .magnet {
            if !mesh && restrictBrush && dragging == nil && start.distance(to:next)*k < 5 {
                if finish { pickBrushAnchor(at:start,scale:k) }
                return
            }
            if samples.isEmpty || dragging == nil {
                samples = [start]; dragging = selection; clear()
            }
            if let last = samples.last, next.distance(to:last)*k > (finish ? 0.01 : 2) {
                if samples.count == 1024 {
                    samples = samples.enumerated().compactMap { $0.offset.isMultiple(of:2) ? $0.element : nil }
                }
                samples.append(next)
            }
            // Full validation (bounds, all animation keys, cage fold over
            // time) is done on lift for costly meshes and large drawings.
            let light = !mesh && (layer?.pointAnimation?.keys.count ?? 0) < 32 &&
                (current?.shapes.reduce(0) { $0+$1.commands.count } ?? 0) < 256
            if finish || (light && samples.count > 1 && samples.count.isMultiple(of:3)) { prepare() }
            return
        }
        if dragging == nil, let art = current {
            let pts = PointEditing.visiblePoints(in:art).filter {
                $0.ref.shape == shape && (mode == .move || $0.ref.role == .anchor)
            }
            guard let hit = pts.min(by:{ $0.position.distance(to:start) < $1.position.distance(to:start) }),
                  hit.position.distance(to:start)*k <= 18 else { return }
            dragging = hit.ref
            command = hit.ref.command; role = hit.ref.role
            refreshPoint()
        }
        guard mode == .move, dragging != nil, start.distance(to:next)*k >= 1 else { return }
        x = number(next.x); y = number(next.y)
        if finish || (layer?.pointAnimation?.keys.count ?? 0) < 32 { prepare() }
    }

    private func number(_ v:Double) -> String {
        String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),v)
    }
    private func clear() { proposal = nil; message = "" }
    private func resetPoint() {
        if pairs { resetPair() }
        brushAnchors.removeAll()
        command = mode == .split ? 1 : 0; role = .anchor; dragging = nil
        refreshPoint()
    }
    private func refreshPoint() {
        clear(); samples = []
        if let art = current, let pt = PointEditing.points(in:art).first(where:{ $0.ref == selection }) {
            x = number(pt.position.x); y = number(pt.position.y)
        } else { x = ""; y = "" }
    }
    private func prepare() {
        clear()
        do {
            let op:VectorAuthoring.Operation
            switch mode {
            case .morph:
                guard let reference else { throw VectorAuthoring.Problem.incompatible }
                op = .morph(reference:reference,shape:otherShape,direction:direction,seam:seam)
            case .weld: op = .weld(other:otherShape,ends:ends,tolerance:tolerance)
            case .visibility: op = .visibility(command:command,hidden:!pointHidden)
            case .junction: op = .junction(command:command,other:otherShape,anchor:otherCommand,tolerance:tolerance)
            case .release: op = .release(command:command)
            case .move:
                guard let ax = Double(x.replacingOccurrences(of:",",with:".")),
                      let ay = Double(y.replacingOccurrences(of:",",with:".")) else {
                    throw VectorAuthoring.Problem.input
                }
                op = .move(command:command,role:role,target:Vec2(ax,ay),link:role == .anchor ? .free : link)
            case .curve: op = .curvature(command:command,amount:amount)
            case .split: op = .split(command:command,t:split)
            case .erase: op = .delete(command:command)
            case .magnet:
                let selected:[Int]? = !mesh && restrictBrush ? brushAnchors.sorted() : nil
                if selected?.isEmpty == true { throw VectorAuthoring.Problem.selection }
                op = .magnet(samples:samples,radius:radius,strength:strength,restore:restore,falloff:falloff,anchors:selected)
            }
            let index = mesh ? -1 : shape, useKey = !topology && (restore || keyed || mesh || mode == .morph)
            var draft = vm.project
            let count = try VectorAuthoring.apply(layerID:layerID,shape:index,operation:op,
                                                   time:vm.currentTime,keyed:useKey,in:&draft)
            guard count > 0, let after = draft.layer(layerID) else { message = "未改变任何点。"; return }
            var measured:String?
            if mode == .magnet && !mesh && restrictBrush {
                guard let layer else { throw VectorAuthoring.Problem.stale }
                measured = try VectorAuthoring.magnetReport(brushAnchors.sorted(),shape:index,
                    time:vm.currentTime,before:layer,after:after)
            }
            previewTime = vm.currentTime
            proposal = Proposal(operation:op,epoch:vm.documentEpoch,revision:vm.revision,
                                time:vm.currentTime,shape:index,keyed:useKey,after:after)
            if let measured { message = "仅选中点 · 局部坐标（含重复闭合点）\n" + measured; return }
            if mode == .junction, let art = after.art, let id = art.shapes[shape].pointJunctions?[command] {
                message = "联动 J\(id)： " + art.junctionMembers(id).map { "\($0.shape):\($0.command)" }.joined(separator:"、")
                return
            }
            if mode == .release { message = "将分离 \(shape):\(command)，保持原轨迹。"; return }
            if mode == .visibility { message = pointHidden ? "写入后将在点工具中显示此点。" : "写入后点工具将跳过此点和手柄。"; return }
            if pairs {
                let total = after.pointAnimation?.keys.count ?? 0
                let segments = after.art?.shapes[resultIndex].commands.filter { $0.endPoint != nil }.count ?? 0
                message = "结果 · 形状 \(resultIndex) · \(segments) 个节点命令 · \(total) 个节点帧"
                return
            }
            message = mode == .magnet ? "绿线显示磁笔效果。确认后点「写入工程」。" : "绿线显示将写入的轮廓。"
        } catch { message = error.localizedDescription }
    }
    private func commit() {
        guard let proposal else { return }
        do {
            try vm.commitVectorEdit(layerID:layerID,shape:proposal.shape,operation:proposal.operation,
                                    time:proposal.time,keyed:proposal.keyed,
                                    epoch:proposal.epoch,revision:proposal.revision)
            dismiss()
        } catch { clear(); message = error.localizedDescription }
    }
}
