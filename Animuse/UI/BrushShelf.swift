import SwiftUI

/// Compact strip for changing size, target and drawing guides without leaving
/// the canvas. Normal freehand remains the default tool in existing documents.
struct BrushQuickBar: View {
    @EnvironmentObject private var vm: AppModel
    var body: some View {
        if vm.vectorBrush.tip != .eraser && vm.vectorBrush.activeImage?.channel != .color {
            BrushColorControl(recipe:$vm.vectorBrush).labelsHidden().frame(width:40,height:44)
        }
        Slider(value:$vm.vectorBrush.width,in:1...256,step:1).frame(width:112)
            .accessibilityLabel("矢量笔宽").accessibilityValue("\(Int(vm.vectorBrush.width)) 像素")
        Text("\(Int(vm.vectorBrush.width)) px").monospacedDigit()
        if vm.selectedCelTrack != nil {
            Text("当前画格").foregroundStyle(Theme.secondary)
        } else if vm.vectorBrush.tip == .eraser {
            Text(vm.selectedLayer?.name ?? "先选矢量层").lineLimit(1).foregroundStyle(Theme.secondary)
        } else {
            Toggle("追加到所选层",isOn:$vm.brushOnSelection)
                .toggleStyle(.button).tint(vm.brushOnSelection ? Theme.accent : Theme.secondary)
        }
        Picker("绘制辅助",selection:$vm.drawingGuide) {
            ForEach(DrawingGuide.allCases) { guide in Text(guide.title).tag(guide) }
        }.pickerStyle(.menu).accessibilityIdentifier("drawing.guide")
        Button("普通笔") { vm.useVectorBrush = false }.buttonStyle(.bordered)
            .accessibilityIdentifier("brush.ordinary")
    }
}

private struct BrushColorControl: View {
    @Binding var recipe: VectorBrush.Recipe
    var body: some View {
        ColorPicker("画笔颜色",selection:Binding(
            get:{ Color(hexString:recipe.color) },
            set:{ recipe.color = String($0.hexString.prefix(7)) }
        ),supportsOpacity:false)
    }
}

/// The working copy is committed only on “使用画笔”; dismissing a sheet does
/// not silently switch the active tool or target. Presets are explicit saves.
struct BrushShelf: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("animuse.vectorBrush.shelf.v1") private var stored = Data()
    @State private var recipe = VectorBrush.Recipe()
    @State private var append = false
    @State private var folder = "我的画笔"
    @State private var name = ""
    @State private var notice = ""
    @State private var pendingDelete: VectorBrush.Preset?
    @State private var loaded = false
    @State private var level = 3
    @State private var sampleMode = VectorBrush.ImageStamp.Channel.alpha
    @State private var sampleEdge = 16
    @State private var sampling:Task<Void,Never>?
    @State private var samplingError = ""
    // Decode sampled RGBA tips only when the shelf changes, not for every
    // folder and every live size/angle slider update.
    @State private var shelf = [VectorBrush.Preset]()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    sample
                    ForEach(VectorBrush.Family.allCases,id:\.self) { family in
                        familyRow(family)
                    }
                } header: { Text("笔尖与实时预览") }
                Section {
                    controls
                } footer: { Text(usage) }
                if recipe.tip == .stamp {
                    imageSampler
                    if recipe.imageStamp == nil { stampEditor }
                }
                storage
            }
            .disabled(sampling != nil)
            .navigationTitle("画笔库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("brush.cancel")
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button("使用画笔") {
                        vm.vectorBrush = recipe
                        vm.brushOnSelection = append
                        vm.useVectorBrush = true
                        dismiss()
                    }.disabled(!recipe.valid || sampling != nil).accessibilityIdentifier("brush.use")
                }
            }
        }
        .onChange(of:stored,initial:true) { _,data in shelf = VectorBrush.Preset.load(data) }
        .onDisappear { sampling?.cancel() }
        .onAppear {
            guard !loaded else { return }
            loadRecipe(vm.vectorBrush)
            append = vm.brushOnSelection
            loaded = true
        }
        .confirmationDialog("移除收藏的画笔？",isPresented:Binding(
            get:{ pendingDelete != nil },set:{ if !$0 { pendingDelete = nil } }
        ),presenting:pendingDelete) { item in
            Button("删除「\(item.name)」",role:.destructive) {
                persist(VectorBrush.Preset.load(stored).filter { $0.id != item.id })
                pendingDelete = nil
            }
        }
    }

    private var usage:String {
        if recipe.tip == .eraser {
            return "橡皮切开所选普通矢量画稿，命中描边会转为填充轮廓。红色为擦除范围；松手才写入，整笔可撤销。"
        }
        if vm.selectedCelTrack != nil {
            return "写入当前画稿。在保持区间内自动复制并切分；直接改复用画稿会影响复用它的其他帧。"
        }
        if recipe.tip == .blob {
            return "追加到所选层时，融合笔会合并顶端相交的同色填充。手指使用固定压力，Apple Pencil 使用逐点压力。"
        }
        if recipe.activeImage != nil { return "印章按原图比例绘制，笔宽是长边像素数。上方预览单次落笔，松手写入可编辑的矢量轮廓。" }
        return "笔尖按工程像素绘制，可切到点编辑修改轮廓。预览按压感从轻到重再收笔。"
    }

    private var sample:some View {
        Canvas { context,size in
            // Stable swatch scale so large nib settings don't clip the card.
            var swatch = recipe
            if swatch.activeImage != nil {
                swatch.width = 60
                let center = Vec2(Double(size.width)/2,Double(size.height)/2)
                if let art = try? swatch.preview(points:[center],pressure:[1]) {
                    VectorBrushPreview.draw(art,erasing:false,in:&context)
                }
                return
            }
            swatch.width = 28
            let length = max(42,Double(size.width)-46)
            let dots = (0...16).map { i -> Vec2 in
                let t = Double(i)/16
                return Vec2(23 + length*t,Double(size.height)/2 - 15*sin(t*Double.pi*2))
            }
            let forces = (0...16).map { 0.22 + 0.77*sin(Double($0)*Double.pi/16) }
            // Match CanvasOverlay: the authored centreline alone does not
            // show variable widths or alpha. Expand it to the real ribbons.
            if let source = try? swatch.preview(points:dots,pressure:forces),
               let art = try? source.drawingSlots(at:0).painted {
                VectorBrushPreview.draw(art,erasing:swatch.tip == .eraser,in:&context)
            } else {
                context.draw(Text("纹理为空或过密").font(.caption),at:CGPoint(x:size.width/2,y:size.height/2))
            }
        }
        .frame(height:88)
        .background(Color(white:0.94),in:RoundedRectangle(cornerRadius:15))
        .accessibilityLabel(recipe.activeImage == nil ? recipe.tip.title + " · 28 像素压感示意" : "图片印章 · 60 像素单次落笔")
    }

    private func familyRow(_ family:VectorBrush.Family) -> some View {
        HStack(spacing:8) {
            Text(family.rawValue).font(.caption).foregroundStyle(.secondary)
            ForEach(VectorBrush.Tip.allCases.filter { $0.family == family },id:\.self) { tip in
                Button(tip.title) { recipe.tip = tip }
                    .font(.subheadline)
                    .buttonStyle(.bordered)
                    .tint(recipe.tip == tip ? Theme.accent : Theme.secondary)
                    .accessibilityAddTraits(recipe.tip == tip ? .isSelected : [])
                    .accessibilityIdentifier("brush.tip." + tip.rawValue)
            }
        }
    }

    @ViewBuilder private var controls:some View {
        HStack {
            Text("笔宽")
            Slider(value:$recipe.width,in:1...256,step:1).accessibilityLabel("笔宽")
            Text("\(Int(recipe.width)) px").monospacedDigit()
        }
        if recipe.tip != .eraser {
            if recipe.activeImage?.channel != .color { BrushColorControl(recipe:$recipe) }
            if vm.selectedCelTrack == nil {
                Toggle("追加到所选矢量层",isOn:$append)
            }
        }
        if recipe.tip == .freehand {
            HStack {
                Text("压感透明")
                Slider(value:Binding(get:{ Double(recipe.activePressureOpacity) },set:{ value in
                    recipe.pressureOpacity = Int(value.rounded())
                }),in:0...100,step:1)
                    .accessibilityLabel("压力控制不透明度")
                    .accessibilityIdentifier("brush.pressureOpacity")
                Text("\(recipe.activePressureOpacity)%").monospacedDigit()
            }
            if recipe.activePressureOpacity > 0 {
                Toggle("等宽，只用压力控制透明度", isOn:Binding(
                    get:{ recipe.activeFixedWidth },set:{ recipe.fixedWidth = $0 }))
                    .accessibilityIdentifier("brush.fixedWidth")
                Text("轻按更淡，重按更实。手指保持满压。落笔后可在「笔锋与线条动画」重调。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if recipe.tip.usesSpace {
            HStack {
                Text("间距")
                Slider(value:$recipe.spacing,in:0.25...4,step:0.05).accessibilityLabel("间距")
                Text(String(format:"%.2f×",recipe.spacing)).monospacedDigit()
            }
        }
        if recipe.tip.usesAngle {
            HStack {
                Text("角度")
                Slider(value:$recipe.angle,in:-360...360,step:1).accessibilityLabel("角度")
                Text("\(Int(recipe.angle))°").monospacedDigit()
            }
        }
        if recipe.tip.usesSeed {
            Stepper("纹理种子 · \(recipe.seed)",value:$recipe.seed,in:0...1_000_000)
        }
    }

    private var imageSampler:some View {
        Section {
            if let stamp = recipe.imageStamp {
                HStack {
                    Text("\(stamp.channel.title) · \(stamp.columns) × \(stamp.rows)")
                    Spacer()
                    Button("改用手绘纹理") { recipe.imageStamp = nil }
                        .buttonStyle(.borderless)
                }
            }
            DisclosureGroup("从工程图片制作印章") {
                Picker("取样方式",selection:$sampleMode) {
                    ForEach(VectorBrush.ImageStamp.Channel.allCases,id:\.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }.pickerStyle(.segmented)
                Picker("长边采样格数",selection:$sampleEdge) {
                    ForEach(VectorBrush.ImageStamp.edges,id:\.self) { edge in
                        Text("\(edge)").tag(edge)
                    }
                }.pickerStyle(.segmented)
                let sources = vm.project.layers.filter { $0.kind == .image && $0.assetID != nil }
                if sources.isEmpty {
                    Text("先从对话框导入一张 PNG 图片。").font(.caption)
                } else {
                    Menu("选取图片图层并采样") {
                        ForEach(sources,id:\.id) { source in
                            Button(source.name) { capture(source.id) }
                        }
                    }.accessibilityIdentifier("brush.capture")
                }
            }
            if sampling != nil { ProgressView("正在采样…") }
            if !samplingError.isEmpty { Text(samplingError).font(.caption).foregroundStyle(.secondary) }
        } header: { Text("图片印章") }
          footer: { Text("采样嵌入的原图，保留比例。透明度和暗度使用画笔颜色；原色保留图中颜色。最高支持 64 格。图案复杂时请降低格数或分笔绘制；超过矢量预算的笔迹不会提交。") }
    }

    @MainActor private func capture(_ id:UUID) {
        guard sampling == nil else { return }
        let project = vm.project, epoch = vm.documentEpoch, revision = vm.revision
        let edge = sampleEdge, mode = sampleMode
        samplingError = ""
        sampling = Task { @MainActor in
            defer { sampling = nil }
            let work = Task.detached(priority:.userInitiated) {
                let surface = try MeshStage.Surface.snapshot(id,in:project)
                try Task.checkCancellation()
                return try VectorBrush.ImageStamp(surface,channel:mode,edge:edge)
            }
            do {
                let stamp = try await withTaskCancellationHandler(operation:{ try await work.value },
                                                                  onCancel:{ work.cancel() })
                guard !Task.isCancelled else { return }
                guard vm.documentEpoch == epoch, vm.revision == revision else {
                    samplingError = "工程已更改，请重新采样。"
                    return
                }
                recipe.imageStamp = stamp
            } catch {
                if !Task.isCancelled { samplingError = error.localizedDescription }
            }
        }
    }

    private var stampEditor:some View {
        Section {
            Picker("墨量",selection:$level) {
                Text("空").tag(0)
                Text("浅").tag(1)
                Text("中").tag(2)
                Text("实").tag(3)
            }.pickerStyle(.segmented)
            let bytes = Array(recipe.texture.utf8)
            Grid(horizontalSpacing:3,verticalSpacing:3) {
                ForEach(0..<8,id:\.self) { row in
                    GridRow {
                        ForEach(0..<8,id:\.self) { col in
                            stampCell(row*8+col,bytes)
                        }
                    }
                }
            }.frame(maxWidth:.infinity)
            HStack {
                Button("清空") { recipe.texture = String(repeating:"0",count:64) }
                Spacer()
                Button("恢复印章") { recipe.texture = VectorBrush.sampleTexture }
            }.buttonStyle(.borderless)
        } header: { Text("自绘纹理 · 8 × 8") }
          footer: { Text("先选墨量，再点格子。空、浅、中、实对应透明度 0、1/3、2/3、1。") }
    }

    private func stampCell(_ index:Int,_ bytes:[UInt8]) -> some View {
        let value = bytes.indices.contains(index) ? Int(bytes[index])-48 : 0
        return Button {
            var buffer = Array(recipe.texture.utf8)
            guard buffer.indices.contains(index) else { return }
            buffer[index] = UInt8(level+48)
            recipe.texture = String(decoding:buffer,as:UTF8.self)
        } label: {
            RoundedRectangle(cornerRadius:4)
                .fill(Color(hexString:recipe.color).opacity(Double(value)/3))
                .overlay(RoundedRectangle(cornerRadius:4).stroke(.secondary.opacity(0.3)))
                .frame(minWidth:22,maxWidth:35,minHeight:30,maxHeight:35)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
         .accessibilityLabel("第 \(index/8+1) 行第 \(index%8+1) 列，墨量 \(value)")
    }

    private var storage:some View {
        Section {
            TextField("分类",text:$folder).accessibilityIdentifier("brush.folder")
            TextField("画笔名称",text:$name).accessibilityIdentifier("brush.name")
            Button("收藏当前参数") { savePreset() }
                .disabled(!recipe.valid || !VectorBrush.Preset.validName(folder) || !VectorBrush.Preset.validName(name))
                .accessibilityIdentifier("brush.save")
            if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.secondary) }
            ForEach(Array(Set(shelf.map(\.folder))).sorted(),id:\.self) { group in
                DisclosureGroup(group) {
                    ForEach(shelf.filter { $0.folder == group }) { item in
                        HStack {
                            Button {
                                loadRecipe(item.recipe)
                                folder = item.folder
                                name = item.name
                                notice = "已加载「\(item.name)」。"
                            } label: {
                                HStack {
                                    Circle().fill(Color(hexString:item.recipe.color)).frame(width:12,height:12)
                                    Text(item.name)
                                    Text(item.recipe.tip.title).foregroundStyle(.secondary).font(.caption)
                                }
                            }
                            Spacer()
                            Button(role:.destructive) { pendingDelete = item } label: {
                                Image(systemName:"trash")
                            }.accessibilityLabel("移除 " + item.name)
                        }.buttonStyle(.borderless)
                    }
                }
            }
        } header: { Text("本机收藏 · \(shelf.count)/48") }
          footer: { Text("分类和预设只保存在这台设备。画稿保存为矢量轮廓，不依赖收藏。") }
    }

    private func loadRecipe(_ value:VectorBrush.Recipe) {
        recipe = value
        samplingError = ""
        if let stamp = value.activeImage {
            sampleMode = stamp.channel
            sampleEdge = stamp.edge
        }
    }

    private func persist(_ items:[VectorBrush.Preset]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        guard let data = try? encoder.encode(items), VectorBrush.Preset.load(data) == items else {
            notice = "保存失败，请检查参数。"
            return
        }
        stored = data
        notice = "本机画笔库已更新。"
    }

    private func savePreset() {
        // A different window may just have saved to the same library.
        let latest = VectorBrush.Preset.load(stored)
        guard !latest.contains(where:{ $0.folder == folder && $0.name == name }) else {
            notice = "此分类已有同名画笔，请更换名称。"
            return
        }
        guard latest.count < 48 else { notice = "收藏已满，请先移除一个。"; return }
        var snapshot = recipe
        // A leaf or charcoal favorite must not also store an image that
        // happened to be sampled previously in the working copy.
        snapshot.imageStamp = recipe.activeImage
        persist(latest + [VectorBrush.Preset(id:UUID(),folder:folder,name:name,recipe:snapshot)])
    }
}
