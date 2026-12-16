import SwiftUI

struct PaintStyleButton: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    @State private var open = false
    var body: some View {
        Button { vm.pause(); open = true } label: {
            Label("渐变与共享样式…", systemImage: "paintpalette")
        }
        .font(.caption)
        .buttonStyle(.bordered)
        .accessibilityIdentifier("paint.open")
        .sheet(isPresented: $open) { PaintStyleSheet(layerID: layer.id).environmentObject(vm) }
    }
}

private struct PaintDraft {
    var name = ""
    var stops = [GradientStop(offset:0,hex:"#5268EE"),GradientStop(offset:1,hex:"#B4F2FF")]
    var radial = false
    var start = Vec2(0,0.5)
    var end = Vec2(1,0.5)
    var radius = 0.5
    var selected = 0

    var gradient: Gradient {
        Gradient(stops:stops,start:start,end:end,radial:radial,radius:radial ? radius : nil)
    }

    mutating func load(_ shape: VectorShape, at time: Double?, defaultName: String) {
        let style = shape.paintStyle
        let linked = style?.name ?? ""
        name = linked.isEmpty ? defaultName : linked
        let sample = time.flatMap { style?.sample(at:$0) } ?? shape.gradient
        let first = sample?.fromHex ?? shape.fillHex
        let last = sample?.toHex ?? HexColor.lighter(first,0.65)
        let provided = sample?.stops ?? []
        stops = (2...32).contains(provided.count) ? provided : [
            GradientStop(offset:0,hex:first),GradientStop(offset:1,hex:last)
        ]
        radial = sample?.isRadial == true
        start = sample?.start ?? Vec2(0,0.5)
        end = sample?.end ?? Vec2(1,0.5)
        radius = sample?.radius ?? 0.5
        selected = 0
    }

    mutating func insert() {
        guard stops.count < 32 else { return }
        let j = min(selected+1,stops.count-1)
        let a = stops[j-1], b = stops[j]
        stops.insert(GradientStop(offset:(a.offset+b.offset)/2,hex:HexColor.mix(a.hex,b.hex,0.5)),at:j)
        selected = j
    }
}

/// The preview uses the same CoreGraphics rasterizer as the document. The two
/// draggable handles are start/end or centre/focus in normalized shape units.
private struct PaintPreview: View {
    @Binding var draft: PaintDraft
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Canvas { context, canvas in
                    let g = draft.gradient
                    guard (try? PaintStyle.check(g)) != nil else { return }
                    let rect = Rect(minX:0,minY:0,maxX:Double(canvas.width),maxY:Double(canvas.height))
                    let shape = VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(rect),gradient:g)
                    context.withCGContext { VectorRasterizer.draw(shape,in:$0) }
                }
                .background(Color.secondary.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius:12))
                handle($draft.start,size:size,icon:"1.circle.fill")
                handle($draft.end,size:size,icon:"2.circle.fill")
            }
            .coordinateSpace(name:"paintPreview")
        }
        .frame(height:144)
    }

    private func handle(_ binding: Binding<Vec2>, size: CGSize, icon: String) -> some View {
        let point = binding.wrappedValue
        return Image(systemName:icon)
            .font(.title2).foregroundStyle(.white,.black).shadow(radius:2)
            .frame(width:36,height:36).contentShape(Rectangle())
            .position(x:CGFloat(point.x)*size.width,y:CGFloat(point.y)*size.height)
            .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("paintPreview")).onChanged { value in
                let x = min(1,max(0,value.location.x / max(1,size.width)))
                let y = min(1,max(0,value.location.y / max(1,size.height)))
                binding.wrappedValue = Vec2(Double(x),Double(y))
            })
    }
}

struct PaintStyleSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID
    var paletteOnly = false
    @State private var draft = PaintDraft()
    @State private var shapeIndex = 0
    @State private var keyed = false
    @State private var epoch: UUID?
    @State private var solidRevision: Int?
    @State private var solidHex = ""
    @State private var failure = ""
    @State private var status = ""
    @State private var confirmClear = false
    @State private var showStyles = false

    private var shapes: [VectorShape] { vm.project.layer(layerID)?.art?.shapes ?? [] }
    private var current: VectorShape? { shapes.indices.contains(shapeIndex) ? shapes[shapeIndex] : nil }
    private var style: PaintStyle? { current?.paintStyle }
    private var keyedStyle: Bool { style?.keys.isEmpty == false }
    private var locked: Bool { vm.project.paintReadOnlyLayers.contains(layerID) }
    private var label: String { style?.name ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Button { showStyles = true } label: {
                    Label("共享样式库 · 填色、线色、线宽与笔刷",systemImage:"swatchpalette")
                }.accessibilityIdentifier("style.open")
                if locked { Text("关联画稿只读，请在源工程中修改样式。") }
                if !shapes.isEmpty {
                    Section {
                        Stepper("形状 \(shapeIndex) / \(shapes.count-1)",value:Binding(
                            get:{ shapeIndex },set:{ shapeIndex = $0; reload() }),in:0...(shapes.count-1))
                            .accessibilityIdentifier("paint.shape")
                        if !paletteOnly {
                            PaintPreview(draft:$draft).padding(8)
                            Text(draft.radial ? "拖动 ① 圆心、② 焦点，焦点须在圆内。" : "拖动 ① 起点、② 终点调整方向。")
                                .font(.caption).foregroundStyle(.secondary)
                            controls
                        } else if let current {
                            HStack {
                                RoundedRectangle(cornerRadius:5).fill(Color(hexString:current.fillHex))
                                    .frame(width:36,height:24).overlay(RoundedRectangle(cornerRadius:5).stroke(Color.secondary))
                                Text("底色 " + current.fillHex).font(.footnote.monospaced())
                            }
                        }
                    }
                    .disabled(locked)
                    if let current, VectorSolidFillEdit.eligible(current) || VectorSolidFillEdit.keyEligible(current) {
                        Section("所选形状 · 纯色填充") {
                            HStack {
                                ColorPicker("填充颜色",selection:Binding(get:{ Color(hexString:solidHex) },
                                                                         set:{ solidHex = $0.hexString }),supportsOpacity:true)
                                TextField("#RRGGBBAA",text:$solidHex).monospaced()
                                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                                    .accessibilityIdentifier("paint.solid.rgba")
                            }
                            if VectorSolidFillEdit.eligible(current) {
                                Button("应用纯色",action:saveSolidFill)
                                    .disabled(VectorSolidFillEdit.color(solidHex) == nil ||
                                              VectorSolidFillEdit.color(solidHex) == VectorSolidFillEdit.color(current.fillHex))
                                    .accessibilityIdentifier("paint.solid.commit")
                            }
                            if VectorSolidFillEdit.keyEligible(current), let frame = solidFrame {
                                Button("在第 \(frame) 帧写入填色键") { saveSolidFillKey(frame) }
                                    .disabled(VectorOutlineEdit.rgba(solidHex) == nil)
                                    .accessibilityIdentifier("paint.solid.key")
                            }
                            Text("只改所选形状。填色键连续插值 RGBA，保留设置色、描边、共享线宽与控制点；先移动播放头（第 1 帧或以后）。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }.disabled(locked)
                    }
                    SwatchControls(layerID:layerID, shape:shapeIndex, locked:locked) { label, change in
                        edit(label,change)
                    }
                    if !paletteOnly {
                        colors.disabled(locked)
                        timeline.disabled(locked)
                        library.disabled(locked)
                    }
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
                if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
            }
            .navigationTitle(paletteOnly ? "工程色板" : "渐变与共享样式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
                if !paletteOnly {
                    ToolbarItem(placement:.confirmationAction) {
                        Button(keyed ? "写帧" : "应用") { save() }
                            .disabled(locked || current == nil)
                            .accessibilityIdentifier("paint.apply")
                    }
                }
            }
            .sheet(isPresented:$showStyles,onDismiss:{ reload() }) {
                StyleBookSheet(layerID:layerID,shape:shapeIndex).environmentObject(vm)
            }
            .alert("未修改画稿",isPresented:Binding(get:{ !failure.isEmpty },set:{ if !$0 { failure = "" } })) {
                Button("好",role:.cancel) {}
            } message: { Text(failure) }
            .confirmationDialog("仅移除此形状的渐变及色标帧？",isPresented:$confirmClear) {
                Button("恢复底色",role:.destructive) {
                    edit("恢复底色") { try $0.clearPaintStyle(layerID:layerID,shape:shapeIndex) }
                }
            }
            .onAppear {
                guard epoch == nil else { return }
                epoch = vm.documentEpoch
                if let i = vm.selectedPoint?.shape, shapes.indices.contains(i) { shapeIndex = i }
                reload()
            }
            .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }

    @ViewBuilder private var controls: some View {
        Picker("渐变类型",selection:Binding(get:{ draft.radial },set:{ value in
            draft.radial = value
            draft.start = value ? Vec2(0.5,0.5) : Vec2(0,0.5)
            draft.end = value ? Vec2(0.4,0.5) : Vec2(1,0.5)
        })) {
            Text("线性").tag(false)
            Text("径向").tag(true)
        }.pickerStyle(.segmented).disabled(keyedStyle)
        if draft.radial {
            LabeledContent("半径",value:String(format:"%.3f",draft.radius))
            Slider(value:$draft.radius,in:0.001...4)
            Button("焦点居中") { draft.end = draft.start }
        }
        DisclosureGroup("精确位置") {
            point("①",point:$draft.start)
            point("②",point:$draft.end)
        }
    }

    private func point(_ title: String, point: Binding<Vec2>) -> some View {
        VStack {
            LabeledContent(title,value:String(format:"X %.3f   Y %.3f",point.wrappedValue.x,point.wrappedValue.y))
            Slider(value:point.x,in:0...1,step:0.001)
            Slider(value:point.y,in:0...1,step:0.001)
        }
    }

    private var colors: some View {
        Section("色标 · \(draft.stops.count) / 32") {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(draft.stops.indices,id:\.self) { i in
                        let s = draft.stops[i]
                        Button { draft.selected = i } label: {
                            VStack {
                                Circle().fill(Color(hexString:s.hex)).frame(width:30,height:30)
                                    .overlay(Circle().stroke(draft.selected == i ? Color.accentColor : Color.secondary,
                                                             lineWidth:draft.selected == i ? 3 : 1))
                                Text(String(format:"%.1f%%",s.offset*100)).font(.caption.monospacedDigit())
                            }.padding(4)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if draft.stops.indices.contains(draft.selected) { stopEditor(draft.selected) }
            HStack {
                Button("插入色标") { draft.insert() }.disabled(draft.stops.count >= 32 || keyedStyle)
                    .accessibilityIdentifier("paint.insert")
                Spacer()
                Button("删除色标",role:.destructive) {
                    guard draft.stops.count > 2 else { return }
                    draft.stops.remove(at:draft.selected)
                    draft.selected = min(draft.selected,draft.stops.count-1)
                }.disabled(draft.stops.count <= 2 || keyedStyle)
            }.buttonStyle(.borderless)
            Button("相邻两色之间插入硬边") {
                guard !keyedStyle, let result = PaintEdgeEdit.inserting(in:draft.stops,after:draft.selected) else { return }
                draft.stops = result.stops
                draft.selected = result.index
            }
            .disabled(keyedStyle || PaintEdgeEdit.inserting(in:draft.stops,after:draft.selected) == nil)
            .accessibilityIdentifier("paint.edge.insert")
            Button("整条渐变改为当前纯色") {
                let hex = draft.stops[draft.selected].hex
                for i in draft.stops.indices { draft.stops[i].hex = hex }
            }
            if keyedStyle { Text("如需改变色标数量或类型，请先移除已有色标帧。").font(.caption) }
        }
    }

    private func stopEditor(_ i:Int) -> some View {
        let left = i == 0 ? 0 : draft.stops[i-1].offset
        let right = i+1 == draft.stops.count ? 1 : draft.stops[i+1].offset
        let hex = Binding<String>(get:{ draft.stops.indices.contains(i) ? draft.stops[i].hex : "#000000" },
                                  set:{ if draft.stops.indices.contains(i) { draft.stops[i].hex = $0 } })
        return VStack {
            HStack {
                ColorPicker("颜色",selection:Binding(get:{Color(hexString:hex.wrappedValue)},
                                                   set:{hex.wrappedValue = $0.hexString}),supportsOpacity:true)
                TextField("#RRGGBBAA",text:hex).font(.body.monospaced())
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .accessibilityIdentifier("paint.rgba")
            }
            if let band = PaintEdgeEdit.group(in:draft.stops,at:i) {
                LabeledContent("整体移动硬边",value:String(format:"%.1f%%",draft.stops[i].offset*100))
                Slider(value:Binding(get:{ draft.stops.indices.contains(i) ? draft.stops[i].offset : 0 },
                                   set:{ PaintEdgeEdit.move(in:&draft.stops,at:i,to:$0) }),
                       in:0...1,step:0.001)
                    .accessibilityLabel("整体移动硬边")
                    .accessibilityIdentifier("paint.edge.position")
                Text("上方滑杆一起移动同位置的 \(band.count) 个色标，下方仅调整当前色标。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Slider(value:Binding(get:{ draft.stops.indices.contains(i) ? draft.stops[i].offset : 0 },
                               set:{ if draft.stops.indices.contains(i) { draft.stops[i].offset = min(right,max(left,$0)) } }),
                   in:0...1,step:0.001)
                .accessibilityLabel("当前色标位置")
        }
    }

    private var timeline: some View {
        Section("色标动画") {
            Toggle("写入当前时间",isOn:Binding(get:{keyed},set:{ keyed = $0; if keyedStyle { reload() } }))
                .accessibilityIdentifier("paint.key")
            if keyed {
                Text("先选时间，再编辑色标。切换到其他时间会载入已保存的动画。")
                    .font(.caption).foregroundStyle(.secondary)
                Text(vm.frameLabel).font(.body.monospacedDigit())
                Slider(value:Binding(get:{vm.currentTime},set:{ t in
                    let fps = max(1,vm.project.frameRate)
                    vm.scrub(to:(t*fps).rounded()/fps)
                    if keyedStyle { reload() }
                }),in:0...max(0.001,vm.project.duration))
            }
            if !keyed, let base = style?.base, let first = style?.keys.first,
               first.time == 0, first.gradient != base {
                Text("已有独立的起始帧。修改动画请打开「写入当前时间」。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(style?.keys ?? [],id:\.time) { key in
                HStack {
                    Button(String(format:"定位 %.3f s",key.time)) {
                        vm.scrub(to:key.time); keyed = true; reload()
                    }
                    Spacer()
                    Button("删帧",role:.destructive) {
                        edit("删除色标帧") { try $0.removePaintKey(layerID:layerID,shape:shapeIndex,time:key.time) }
                    }
                }.buttonStyle(.borderless)
            }
        }
    }

    private var library: some View {
        Section("本工程 · 共享样式") {
            TextField("样式名称",text:$draft.name).accessibilityIdentifier("paint.name")
            if !label.isEmpty {
                Text("已关联 \(vm.project.paintUseCount(label)) 个形状。同名应用会同步修改，换新名称则另存一份。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("解除关联，保留动画") {
                    edit("解除样式关联") { try $0.detachPaintStyle(layerID:layerID,shape:shapeIndex) }
                }
            }
            ForEach(vm.project.paintStyles,id:\.name) { item in
                Button {
                    edit("关联样式") { try $0.linkPaintStyle(layerID:layerID,shape:shapeIndex,name:item.name) }
                } label: {
                    HStack {
                        Circle().fill(Color(hexString:item.base.fromHex)).frame(width:18,height:18)
                        Text(item.name)
                        Spacer()
                        Text(item.name == label ? "已关联" : "关联").foregroundStyle(.secondary)
                    }
                }.disabled(item.name == label)
            }
            if current?.gradient != nil {
                Button("移除本形状渐变…",role:.destructive) { confirmClear = true }
            }
        }
    }

    private func reload() {
        guard let source = current else { return }
        var i = 1
        let names = Set(vm.project.paintStyles.map(\.name))
        while names.contains("渐变 \(i)") { i += 1 }
        draft.load(source,at:keyed ? vm.currentTime : nil,defaultName:"渐变 \(i)")
        solidHex = source.paintStyle?.sample(at:vm.currentTime).fromHex ?? source.fillHex
        solidRevision = vm.revision
        status = ""
    }

    private func saveSolidFill() {
        guard let epoch, let solidRevision else { return }
        do {
            try vm.editVectorSolidFill(layer:layerID,shape:shapeIndex,colorHex:solidHex,
                                       epoch:epoch,revision:solidRevision)
            reload()
            status = "已修改所选形状的填色"
            vm.showToast(status)
        } catch {
            failure = error.localizedDescription
            reload()
        }
    }

    private var solidFrame:Int? {
        guard let n = Int(exactly:(vm.currentTime * vm.project.frameRate).rounded()),
              VectorSolidFillEdit.keyTime(n,in:vm.project) != nil else { return nil }
        return n
    }

    private func saveSolidFillKey(_ frame:Int) {
        guard let epoch, let solidRevision else { return }
        do {
            try vm.editVectorSolidFillKey(layer:layerID,shape:shapeIndex,frame:frame,colorHex:solidHex,
                                          epoch:epoch,revision:solidRevision)
            reload()
            status = "已写入第 \(frame) 帧填色键"
            vm.showToast(status)
        } catch {
            failure = error.localizedDescription
            reload()
        }
    }

    private func save() {
        edit(keyed ? "写入色标帧" : "应用共享渐变") {
            try $0.setPaintStyle(layerID:layerID,shape:shapeIndex,name:draft.name,
                                 gradient:draft.gradient,time:keyed ? vm.currentTime : nil)
        }
    }

    private func edit(_ label: String, _ update:(inout Project) throws -> Void) {
        guard epoch == vm.documentEpoch else { dismiss(); return }
        do {
            var copy = vm.project
            try update(&copy)
            if copy != vm.project { vm.mutate(label:label,coalesce:0) { $0 = copy } }
            reload()
            status = "已完成：\(label)"
            vm.showToast(status)
        } catch { failure = error.localizedDescription }
    }
}

private struct SwatchControls: View {
    @EnvironmentObject private var vm: AppModel
    let layerID: UUID
    let shape: Int
    let locked: Bool
    let commit: (String, (inout Project) throws -> Void) -> Void
    @State private var name = ""
    @State private var codes = "#0F2847 #148D96 #F8C65B #FFF3D8"
    @State private var stroke = false
    @State private var pending: String?
    @State private var replacing = false

    private func apply(_ label:String,_ change:SwatchBook.Edit) {
        commit(label) { p in
            try SwatchBook.apply(change,in:&p)
            try ProjectFile.validate(p)
        }
    }
    private var colors: [String] {
        codes.split(whereSeparator:{ $0.isWhitespace || $0 == "," || $0 == "，" }).map(String.init)
    }
    var body: some View {
        Section {
            if let book = vm.project.swatchBook, let current = book.current {
                Picker("当前色板",selection:Binding(get:{book.selected},set:{ apply("切换色板",.select($0)) })) {
                    ForEach(book.palettes,id:\.name) { item in Text(item.name).tag(item.name) }
                }
                Picker("应用到形状 \(shape)",selection:$stroke) {
                    Text("填充").tag(false)
                    Text("描边").tag(true)
                }.pickerStyle(.segmented)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:62))]) {
                    ForEach(current.colors.indices,id:\.self) { index in
                        let code = current.colors[index]
                        Button {
                            apply("色板上色",.paint(current.name,index,layerID,[shape],stroke:stroke))
                        } label: {
                            VStack(spacing:3) {
                                RoundedRectangle(cornerRadius:7).fill(Color(hexString:code))
                                    .frame(height:34).overlay(RoundedRectangle(cornerRadius:7).stroke(Color.secondary.opacity(0.35)))
                                Text("\(index)").font(.caption.monospacedDigit())
                            }
                        }.buttonStyle(.plain).disabled(locked)
                            .accessibilityLabel("色号 \(index)，\(code)")
                            .accessibilityIdentifier("swatches.slot.\(index)")
                    }
                }
                Button("载入色值以编辑") { name = current.name; codes = current.colors.joined(separator:" ") }
                Button("删除当前色板",role:.destructive) { pending = current.name; replacing = false }
            }
            DisclosureGroup("新建或修改色板") {
                TextField("名称",text:$name)
                TextField("#RRGGBB，多个用空格分开",text:$codes,axis:.vertical)
                    .monospaced().lineLimit(2...5).autocorrectionDisabled()
                Button("从本层画稿取色并新建") { apply("提取色板",.collect(name,layerID)) }
                    .disabled(!SwatchBook.nameOK(name))
                let images = vm.project.layers.filter { $0.kind == .image && $0.assetID != nil }
                if !images.isEmpty {
                    Menu("从工程图片提取主色") {
                        ForEach(images) { layer in
                            Button(layer.name) { apply("提取图片主色",.collect(name,layer.id)) }
                        }
                    }.disabled(!SwatchBook.nameOK(name))
                    Text("按可见面积提取最多 24 种主色，忽略近透明像素。").font(.caption)
                }
                if vm.project.swatchBook?.palettes.contains(where:{ $0.name == name }) == true {
                    Button("替换同名色板") { pending = name; replacing = true }
                        .disabled(!SwatchBook.validColors(colors))
                } else {
                    Button("保存并选用") { apply("新建色板",.save(name,colors,replace:false)) }
                        .disabled(!SwatchBook.nameOK(name) || !SwatchBook.validColors(colors))
                        .accessibilityIdentifier("swatches.save")
                }
            }
        } header: { Text("工程色板") } footer: {
            Text("色号从 0 开始。轻点颜色应用到当前形状，改动色板不会回改已上色的画稿。")
        }
        .confirmationDialog(replacing ? "替换色板？" : "删除色板？",
            isPresented:Binding(get:{pending != nil},set:{ if !$0 { pending = nil } }),
            titleVisibility:.visible, presenting:pending) { selected in
            Button(replacing ? "替换「\(selected)」" : "删除「\(selected)」",role:.destructive) {
                if replacing { apply("替换色板",.save(selected,colors,replace:true)) }
                else { apply("删除色板",.delete(selected)) }
            }
        }
    }
}
