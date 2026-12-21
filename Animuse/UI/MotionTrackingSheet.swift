import SwiftUI

/// The first tap picks a seed in the image, not in a padded preview frame. Before
/// applying, scrub the sampled exposures to inspect the measured path against
/// the original pictures. Nothing is committed as the cursor is moved.
struct MotionTrackingSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var sourceID: UUID?
    @State private var targetID: UUID?
    @State private var mode: MotionTracking.Mode = .follow
    @State private var seed: Vec2?
    @State private var maxGap = 0
    @State private var twoPoints = false
    @State private var second: Vec2?
    @State private var pointCount = 2
    @State private var rejectOne = false
    @State private var more: [Vec2] = []
    @State private var radiusOverrides: [Int:TrackingRadii] = [:]
    @State private var radiusSlot = 0
    @State private var showRadii = false
    @State private var image: CGImage?
    @State private var resetText = ""
    @State private var resetImage: CGImage?
    @State private var resetRead: Task<Void,Never>?
    @State private var resetToken = UUID()
    @State private var reseed: MotionTracking.Reseed?
    @State private var range = RangeFields()
    @State private var reading: Task<Void, Never>?
    @State private var readToken = UUID()
    @State private var index = 0
    @State private var proposal: Proposal?
    @State private var failure: String?
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()

    private struct Proposal {
        let preview: MotionTracking.Preview
        let source: Project
        let epoch: UUID
        let revision: Int
    }
    private struct RangeFields: Equatable {
        var enabled = false
        var first = ""
        var last = ""
        var window: MotionTracking.Window? {
            func number(_ s:String) -> Int? {
                guard (1...8).contains(s.utf8.count), s.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
                return Int(s)
            }
            guard enabled, let a = number(first), let b = number(last) else { return nil }
            return MotionTracking.Window(first:a,last:b)
        }
    }
    private var sources: [Layer] { vm.project.layers.filter(MotionTracking.isSequence) }
    private var targets: [Layer] { vm.project.layers.filter(MotionTracking.targetCandidate) }
    private var target: UUID? { mode == .stabilize ? sourceID : targetID }
    private var anchors: [Vec2] {
        guard let seed else { return [] }
        guard twoPoints, let second else { return [seed] }
        return [seed,second] + more
    }
    private var requestedRadii: [TrackingRadii?] {
        radiusOverrides.isEmpty ? [] : anchors.indices.map { radiusOverrides[$0] }
    }

    var body: some View {
        NavigationStack {
            Form {
                if sources.isEmpty {
                    Section {
                        ContentUnavailableView("先导入参考素材", systemImage: "scope",
                            description: Text("从图层的添加菜单导入视频抽帧或至少两张图片。长按序列也可以进入跟踪。"))
                    }.accessibilityIdentifier("tracking.empty")
                } else {
                    configuration
                    if reading != nil { ProgressView("正在读取区间首帧…") }
                    if let image {
                        Section(proposal == nil ? "轻点首帧中的清晰角点" : "核对跟踪位置") {
                            photo(image)
                            if let point = seed {
                                Text(String(format: "首帧归一化坐标  %.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), point.x,point.y))
                                    .font(.caption.monospacedDigit()).textSelection(.enabled)
                            }
                            if twoPoints {
                                if let second {
                                    Text(String(format: "第二点  %.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), second.x,second.y))
                                        .font(.caption.monospacedDigit()).textSelection(.enabled)
                                } else if seed != nil {
                                    Text("再选同一刚体上的第二点，离第一点远一些。").font(.footnote)
                                }
                                if pointCount >= 4 {
                                    Toggle("允许剔除一个明显离群点",isOn:$rejectOne)
                                        .onChange(of:rejectOne) { _,_ in reset() }
                                    Text("每张最多一个，多个候选或特征丢失时仍停下。").font(.caption)
                                }
                                if pointCount > 2 {
                                    ForEach(more.indices,id:\.self) { j in
                                        Text("第 \(j+3) 点  \(more[j].x, specifier:"%.5f"), \(more[j].y, specifier:"%.5f")")
                                            .font(.caption.monospacedDigit()).textSelection(.enabled)
                                    }
                                    if proposal == nil && second != nil && more.count < pointCount-2 {
                                        Text("请继续选取第 \(more.count+3) 个特征点。").font(.footnote)
                                    }
                                }
                                if seed != nil && proposal == nil && job == nil {
                                    if twoPoints && second != nil {
                                        Button("撤销上一个点") {
                                            if more.isEmpty { second = nil } else { more.removeLast() }
                                            trimRadii()
                                            failure = nil
                                        }
                                    }
                                    Button("清除选点") { clearPoints(); failure = nil }
                                }
                            }
                            if seed != nil && proposal == nil && job == nil {
                                if range.window != nil {
                                    radiusControls(image)
                                    if !twoPoints && maxGap == 0 { reseedControls }
                                }
                                else { Text("要为各点调整模板和搜索半径，请先指定跟踪区间。").font(.caption).foregroundStyle(.secondary) }
                            }
                            if let proposal { review(proposal) }
                            else if job != nil {
                                ProgressView("正在本机逐张分析…")
                                Button("停止分析", role: .cancel) { stop() }
                            } else {
                                Button("分析运动") { analyze() }
                                    .accessibilityIdentifier("tracking.analyze")
                                    .disabled(seed == nil || target == nil || (!resetText.isEmpty && reseed == nil) || (twoPoints && (second == nil || more.count != pointCount-2)))
                            }
                        }
                    }
                    if let failure {
                        Text(failure).foregroundStyle(.red).accessibilityIdentifier("tracking.failure")
                    }
                    Text("单点测平移，2–\(MotionTracking.markerLimit) 点可测旋转和等比缩放。多点须在同一刚体上。最多 180 张。没有足够纹理、目标出画或多处相似时会停止。参考素材只在本机分析，不会传给模型。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("运动跟踪与稳像")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { stop(); dismiss() }.accessibilityIdentifier("tracking.close")
                }
                if let proposal {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("写入关键帧") { apply(proposal) }.accessibilityIdentifier("tracking.apply")
                    }
                }
            }
            .onAppear {
                vm.pause()
                let selected = vm.selection.layerID
                sourceID = sources.first(where: { $0.id == selected })?.id ?? sources.first?.id
                targetID = targets.first(where: { $0.id == selected })?.id
                if targets.isEmpty { mode = .stabilize }
            }
            .onDisappear { cancelRead(); clearReseed(); stop() }
            .onChange(of: vm.documentEpoch) { _,_ in stop(); dismiss() }
            .onChange(of: vm.revision) { _,_ in changeReference() }
            .onChange(of: sourceID) { _,_ in changeReference() }
            .onChange(of: range) { _,_ in changeReference() }
            .onChange(of: targetID) { _,_ in reset() }
            .onChange(of: mode) { _,_ in reset() }
            .onChange(of: maxGap) { _,_ in reset(); clearReseed() }
            .onChange(of: twoPoints) { _,_ in reset(); clearReseed(); second = nil; more = []; pointCount = 2; trimRadii() }
            .onChange(of: pointCount) { _,_ in reset(); more = Array(more.prefix(pointCount-2)); trimRadii() }
            .onChange(of: index) { _,_ in loadImage() }
        }
    }

    @ViewBuilder private var windowControls: some View {
        Toggle("只跟踪指定区间", isOn:$range.enabled)
            .accessibilityIdentifier("tracking.window")
        if range.enabled {
            if let source = vm.project.layer(sourceID), let span = MotionTracking.frameExtent(source,in:vm.project) {
                Text("工程帧 \(span.lowerBound)–\(span.upperBound) · \(vm.project.frameClock.label) fps")
                    .font(.caption.monospacedDigit())
            }
            HStack {
                TextField("起始帧", text:$range.first).accessibilityIdentifier("tracking.window.first")
                Text("到")
                TextField("结束帧", text:$range.last).accessibilityIdentifier("tracking.window.last")
            }.textFieldStyle(.roundedBorder).keyboardType(.numberPad)
            Text("工程帧从 0 起，含首尾。请在区间首帧选点。最多 43,200 帧、180 次曝光。首尾外的相邻帧会写入恢复键，区间外保持原位。")
                .font(.caption).foregroundStyle(.secondary)
            if range.window == nil && !range.first.isEmpty && !range.last.isEmpty {
                Text("请输入递增的整数帧号，区间长度为 2–43,200 帧。").font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var configuration: some View {
        Section {
            Picker("参考序列", selection: $sourceID) {
                if sourceID == nil { Text("请选择").tag(nil as UUID?) }
                ForEach(sources) { layer in
                    Text("\(layer.name) · \(layer.anim.switchIndex.keys.count) 张").tag(Optional(layer.id))
                }
            }.accessibilityIdentifier("tracking.source")
            windowControls
            Picker("写入方式", selection: $mode) {
                ForEach(MotionTracking.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            Toggle("多点旋转与缩放", isOn: $twoPoints).accessibilityIdentifier("tracking.pair")
            if twoPoints {
                Stepper("参与拟合的点数  \(pointCount)",value:$pointCount,in:2...MotionTracking.markerLimit)
                    .accessibilityIdentifier("tracking.count")
                Text("依次点选，任意两点至少相距 12 分析像素。贴附以第一点为准，额外点参与旋转和缩放。").font(.footnote)
            }
            Stepper(value: $maxGap, in: 0...MotionTracking.recoveryLimit) {
                Text(maxGap == 0 ? "遮挡补间 · 关闭" : "遮挡补间 · 每段最多 \(maxGap) 张")
            }.accessibilityIdentifier("tracking.maxGap")
            if maxGap > 0 {
                Text("仅补短暂丢失的点，需前后各两张清晰曝光。按曝光时间估计，非实测。重现位置不符、多处相似或跨距超过一秒时停止。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if mode != .stabilize {
                Picker("目标图层", selection: $targetID) {
                    Text("请选择").tag(nil as UUID?)
                    ForEach(targets) { layer in Text(layer.name).tag(Optional(layer.id)) }
                }.accessibilityIdentifier("tracking.target")
                if targets.isEmpty {
                    Text("请先添加顶层未绑骨的文字、图像或矢量层，保持 X/Y 为空。").font(.footnote)
                } else if let a = vm.project.layer(sourceID), let b = vm.project.layer(targetID), a.order >= b.order {
                    Text("目标可能被参考层遮住。写入后可隐藏参考层，或先把目标移到上方。").font(.footnote)
                }
            }
        } footer: {
            Text(mode == .stabilize ? "对参考序列写入反向位移，以首帧的位置为准。边缘不会自动裁切。"
                  : mode == .pin ? "将目标层锚点贴在被跟踪的点上，替换首帧的位置。"
                  : "保留目标首帧位置，跟随参考点的运动。")
        }.disabled(job != nil)
    }

    @ViewBuilder private var reseedControls: some View {
        DisclosureGroup(reseed == nil ? "中途重选同一特征点" : "已在第 \(reseed?.frame ?? 0) 帧重选") {
            Text("外观突变时，指定中间换图的起始帧，轻点新画面中的同一位置。下一张必须匹配，不改变之前的轨迹。")
                .font(.footnote)
            TextField("重选工程帧",text:Binding(get:{ resetText },set:{ text in
                clearReseed(); resetText = text; failure = nil
            })).keyboardType(.numberPad).accessibilityIdentifier("tracking.reseed.frame")
            if resetRead != nil { ProgressView("读取换图帧…") }
            else if let cg = resetImage, let frame = Int(resetText) {
                Image(decorative:cg,scale:1).resizable().aspectRatio(contentMode:.fit)
                    .overlay {
                        GeometryReader { proxy in
                            let size = proxy.size
                            ZStack {
                                Color.clear
                                if let reseed {
                                    Image(systemName:"scope").font(.title).foregroundStyle(.purple)
                                        .shadow(color:.white,radius:2).position(map(reseed.uv,size))
                                }
                            }.contentShape(Rectangle())
                            .onTapGesture(coordinateSpace:.local) { location in
                                guard size.width > 0, size.height > 0 else { return }
                                let uv = Vec2(Double(location.x/size.width),Double(location.y/size.height))
                                reseed = MotionTracking.Reseed(frame:frame,uv:uv)
                                failure = reseed == nil ? MotionTracking.Problem.seed.localizedDescription : nil
                            }
                        }
                    }.frame(maxHeight:260).accessibilityIdentifier("tracking.reseed.image")
                if let reseed {
                    Text("重选第\(frame)帧 \(reseed.uv.x, specifier:"%.6f"),\(reseed.uv.y, specifier:"%.6f")")
                        .font(.caption.monospacedDigit()).textSelection(.enabled)
                } else { Text("请在上图点选同一特征。").font(.footnote) }
            } else {
                Button("读取重选帧") { readReseed() }.disabled(resetText.isEmpty)
                    .accessibilityIdentifier("tracking.reseed.read")
            }
            if !resetText.isEmpty { Button("取消中途重选") { clearReseed(); failure = nil } }
        }
    }

    private func clearReseed() {
        resetToken = UUID(); resetRead?.cancel(); resetRead = nil
        reseed = nil; resetText = ""; resetImage = nil
    }

    private func readReseed() {
        guard let sourceID, let window = range.window, resetRead == nil,
              (1...8).contains(resetText.utf8.count), resetText.utf8.allSatisfy({ (48...57).contains($0) }),
              let frame = Int(resetText) else { failure = MotionTracking.Problem.reseed.localizedDescription; return }
        let token = UUID(), p = vm.project, revision = vm.revision, epoch = vm.documentEpoch
        resetToken = token; failure = nil
        resetRead = Task { @MainActor in
            defer { if token == resetToken { resetRead = nil } }
            do {
                let worker = Task.detached(priority:.userInitiated) {
                    try MotionTracking.reseedPNG(sourceID:sourceID,frame:frame,window:window,in:p)
                }
                let data = try await withTaskCancellationHandler(operation:{ try await worker.value },
                                                                 onCancel:{ worker.cancel() })
                guard !Task.isCancelled, token == resetToken, vm.revision == revision, vm.documentEpoch == epoch,
                      self.sourceID == sourceID, range.window == window, vm.project == p else { return }
                resetImage = try TrackingFrame.thumbnail(data)
            } catch {
                guard !Task.isCancelled, token == resetToken else { return }
                failure = error.localizedDescription
            }
        }
    }

    private func clearPoints() {
        clearReseed()
        seed = nil; second = nil; more = []
        radiusOverrides = [:]; radiusSlot = 0; showRadii = false
    }

    private func trimRadii() {
        let keep = anchors.indices
        radiusOverrides = radiusOverrides.filter { keep.contains($0.key) }
        radiusSlot = min(radiusSlot,max(0,keep.count-1))
    }

    private func radiusControls(_ cg:CGImage) -> some View {
        let automatic = TrackingRadii(width:cg.width,height:cg.height)
        let slots = anchors.indices
        let slot = min(radiusSlot,max(0,slots.count-1))
        let manual = Binding<Bool>(get:{ radiusOverrides[slot] != nil },set:{ enabled in
            guard job == nil, proposal == nil, anchors.indices.contains(slot) else { return }
            radiusOverrides[slot] = enabled ? automatic : nil
            failure = nil
        })
        let current = radiusOverrides[slot] ?? automatic
        return DisclosureGroup("逐点半径 · \(radiusOverrides.count) 个手动",isExpanded:$showRadii) {
            if slots.count > 1 {
                Picker("调整跟踪点",selection:$radiusSlot) {
                    ForEach(slots,id:\.self) { i in
                        Text("第 \(i+1) 点 · " + (radiusOverrides[i]?.label ?? "自动")).tag(i)
                    }
                }.accessibilityIdentifier("tracking.radii.marker")
            }
            Toggle("手动设置第 \(slot+1) 点",isOn:manual).accessibilityIdentifier("tracking.radii.manual")
            if manual.wrappedValue {
                Stepper("模板半径 \(current.template)",value:radiusValue(slot,template:true,automatic:automatic),
                        in:TrackingRadii.templates).accessibilityIdentifier("tracking.radii.template")
                Stepper("搜索半径 \(current.search)",value:radiusValue(slot,template:false,automatic:automatic),
                        in:TrackingRadii.searches).accessibilityIdentifier("tracking.radii.search")
            } else {
                Text("自动 · 模板 \(current.template) / 搜索 \(current.search)").font(.caption)
            }
            if slots.contains(slot) {
                let p = anchors[slot]
                let x = Int(p.x * Double(cg.width)), y = Int(p.y * Double(cg.height))
                if current.bounds(x:x,y:y,width:cg.width,height:cg.height) == nil {
                    Text("模板超出首帧，请减小模板半径或重新选点。").font(.caption).foregroundStyle(.red)
                }
            }
            Text("分析图 \(cg.width) × \(cg.height) 像素。实线是首帧模板，虚线是首轮候选中心范围，靠边会裁短。缩小搜索会忽略框外的相似目标，请逐张核对。")
                .font(.caption).foregroundStyle(.secondary)
        }.accessibilityIdentifier("tracking.radii")
    }

    private func radiusValue(_ slot:Int, template:Bool, automatic:TrackingRadii) -> Binding<Int> {
        Binding(get:{
            let r = radiusOverrides[slot] ?? automatic
            return template ? r.template : r.search
        },set:{ value in
            guard job == nil, proposal == nil, anchors.indices.contains(slot), let r = radiusOverrides[slot],
                  let next = TrackingRadii(template:template ? value : r.template,search:template ? r.search : value)
            else { return }
            radiusOverrides[slot] = next; failure = nil
        })
    }

    @ViewBuilder private func radiusOverlay(_ cg:CGImage, size:CGSize) -> some View {
        if showRadii && range.window != nil && proposal == nil && anchors.indices.contains(radiusSlot) {
            let point = anchors[radiusSlot]
            let x = Int(point.x * Double(cg.width)), y = Int(point.y * Double(cg.height))
            let spec = radiusOverrides[radiusSlot] ?? TrackingRadii(width:cg.width,height:cg.height)
            if let region = spec.bounds(x:x,y:y,width:cg.width,height:cg.height) {
                let sx = size.width / CGFloat(cg.width), sy = size.height / CGFloat(cg.height)
                let side = CGFloat(2*spec.template+1)
                let patch = CGRect(x:CGFloat(x-spec.template)*sx,y:CGFloat(y-spec.template)*sy,width:side*sx,height:side*sy)
                let search = CGRect(x:CGFloat(region.x.lowerBound)*sx,y:CGFloat(region.y.lowerBound)*sy,
                                    width:CGFloat(region.x.count)*sx,height:CGFloat(region.y.count)*sy)
                Path(search).stroke(Color.white,style:StrokeStyle(lineWidth:1.5,dash:[3,2])).shadow(radius:1)
                Path(patch).stroke(Color.cyan,lineWidth:2).shadow(radius:1)
            }
        }
    }

    private func photo(_ cg: CGImage) -> some View {
        Image(decorative: cg, scale: 1).resizable().aspectRatio(contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size
                    let trace = proposal?.preview.samples ?? []
                    let marker = trace.indices.contains(index) ? trace[index].uv : seed
                    let auxiliary = trace.indices.contains(index) ? trace[index].secondUV : second
                    let extras = trace.indices.contains(index) ? trace[index].extraUV : more
                    let flags = trace.indices.contains(index) ? trace[index].extraEstimates : []
                    let firstEstimated = trace.indices.contains(index) && trace[index].firstEstimated
                    let secondEstimated = trace.indices.contains(index) && trace[index].secondEstimated
                    ZStack {
                        Color.clear
                        Path { line in
                            for (i,s) in trace.enumerated() {
                                let pt = map(s.uv, size)
                                if i == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
                            }
                        }.stroke(Color.cyan, lineWidth: 2)
                        Path { line in
                            for i in trace.indices where i > 0 && (trace[i].firstEstimated || trace[i-1].firstEstimated) {
                                line.move(to: map(trace[i-1].uv,size))
                                line.addLine(to: map(trace[i].uv,size))
                            }
                        }.stroke(Color.orange, style: StrokeStyle(lineWidth: 3, dash: [4,2]))
                        ForEach(extras.indices,id:\.self) { j in
                            Text("\(j+3)").font(.caption.bold()).foregroundStyle(.black)
                                .padding(5).background(flags.indices.contains(j) && flags[j] ? Color.orange : Color.mint,in:Circle())
                                .position(map(extras[j],size))
                        }
                        if let marker, let auxiliary {
                            Path { line in
                                line.move(to: map(marker, size)); line.addLine(to: map(auxiliary, size))
                            }.stroke(Color.white, style: StrokeStyle(lineWidth: 1, dash: [3,3]))
                            Image(systemName: "scope").font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(secondEstimated ? Color.orange : Color.pink).shadow(color: .black, radius: 2)
                                .position(map(auxiliary, size))
                        }
                        if let marker {
                            Image(systemName: "scope").font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(firstEstimated ? Color.orange : Color.yellow).shadow(color: .black, radius: 2)
                                .position(map(marker, size))
                        }
                        radiusOverlay(cg,size:size)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { loc in
                        guard proposal == nil, job == nil, size.width > 0, size.height > 0 else { return }
                        let tapped = Vec2(Double(loc.x/size.width),Double(loc.y/size.height))
                        if twoPoints && seed != nil {
                            if second == nil || pointCount == 2 { second = tapped; radiusOverrides[1] = nil }
                            else if more.count < pointCount-2 { more.append(tapped) }
                            else { failure = "选点已满。需要更换请清除选点。"; return }
                        } else { seed = tapped; radiusOverrides[0] = nil }
                        radiusSlot = max(0,anchors.count-1)
                        failure = nil
                    }
                }
            }
            .frame(maxHeight: 280)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("参考帧")
            .accessibilityIdentifier("tracking.image")
    }

    private func map(_ p: Vec2, _ size: CGSize) -> CGPoint {
        CGPoint(x: CGFloat(p.x)*size.width, y: CGFloat(p.y)*size.height)
    }

    @ViewBuilder private func review(_ entry: Proposal) -> some View {
        let shots = entry.preview.samples
        if shots.indices.contains(index) {
            let shot = shots[index]
            if let window = entry.preview.window {
                Text("\(window.label) · 当前曝光起于第 \(Int((shot.time * entry.source.frameRate).rounded())) 帧")
                    .font(.caption.monospacedDigit()).accessibilityIdentifier("tracking.window.review")
                if !entry.preview.requestedRadii.isEmpty {
                    Text(entry.preview.radiiReport).font(.caption.monospacedDigit())
                        .accessibilityIdentifier("tracking.radii.review")
                }
                Button("调整跟踪半径") { reset(); showRadii = true }
            }
            if !shot.extraUV.isEmpty {
                Text("最大拟合误差 \(shot.fitError, specifier:"%.2f") 分析像素").font(.caption.monospacedDigit())
            }
            if maxGap > 0 {
                Text(entry.preview.estimateReport)
                    .font(.footnote).accessibilityIdentifier("tracking.estimates")
            }
            Group {
                if shot.manual {
                    Text("第 \(index+1) / \(shots.count) 张 · 手动重选（紫色键）· 下一张已匹配")
                        .foregroundStyle(.purple)
                } else if shot.estimated {
                    Text("第 \(index+1) / \(shots.count) 张 · \(shot.estimateLabel)（估计）")
                        .foregroundStyle(.orange)
                } else {
                    Text("第 \(index+1) / \(shots.count) 张 · 匹配 \(shot.score, specifier: "%.3f")")
                }
            }.font(.footnote.monospacedDigit()).accessibilityIdentifier("tracking.score")
            Slider(value: Binding(get: { Double(index) }, set: { index = Int($0.rounded()) }),
                   in: 0...Double(shots.count-1), step: 1).accessibilityLabel("查看跟踪结果")
            let channels = twoPoints ? "X、Y、旋转及双轴缩放" : "X、Y"
            Text("\(channels)各 \(entry.preview.keyCount) 个关键帧，含保持帧。写入后可一次撤销。")
                .font(.footnote)
            Button("重新选点") { reset(); clearPoints() }
        }
    }

    private func changeReference() {
        reset(); clearPoints(); loadImage()
    }

    private func cancelRead() {
        readToken = UUID(); reading?.cancel(); reading = nil
    }

    private func loadImage() {
        cancelRead()
        image = nil
        guard let sourceID else { return }
        if let proposal {
            do {
                image = try TrackingFrame.thumbnail(proposal.preview.previewPNG(at:index))
            } catch {
                reset(); failure = error.localizedDescription
            }
            return
        }
        if range.enabled {
            guard let window = range.window else { return }
            let p = vm.project, token = readToken
            // Range typing and scrub changes never synchronously scan a long
            // movie on the UI actor. Discard superseded frames and seeds.
            reading = Task { @MainActor in
                defer { if token == readToken { reading = nil } }
                do {
                    try await Task.sleep(nanoseconds:150_000_000)
                    let worker = Task.detached(priority:.userInitiated) {
                        try MotionTracking.previewPNG(sourceID:sourceID,index:0,window:window,in:p)
                    }
                    let data = try await withTaskCancellationHandler(operation:{ try await worker.value },
                                                                      onCancel:{ worker.cancel() })
                    guard !Task.isCancelled, token == readToken, range.window == window else { return }
                    image = try TrackingFrame.thumbnail(data)
                } catch {
                    guard !Task.isCancelled, token == readToken else { return }
                    failure = error.localizedDescription
                }
            }
            return
        }
        do {
            let data = try MotionTracking.previewPNG(sourceID: sourceID, index: index, in: vm.project)
            image = try TrackingFrame.thumbnail(data)
        } catch {
            failure = error.localizedDescription
            proposal = nil
        }
    }

    private func stop() {
        generation = UUID()
        job?.cancel(); job = nil
    }

    private func reset() {
        stop(); failure = nil; proposal = nil; index = 0
    }

    private func analyze() {
        guard let sourceID, let target, let seed, job == nil else { return }
        let window = range.window
        guard reading == nil, image != nil, !range.enabled || window != nil else { return }
        guard !twoPoints || second != nil else { return }
        let other = twoPoints ? second : nil, gap = maxGap
        let extras = twoPoints ? more : []
        let point = reseed
        guard resetText.isEmpty || (point != nil && point?.frame == Int(resetText)) else { return }
        let robust = twoPoints && pointCount >= 4 && rejectOne
        let radii = requestedRadii
        guard !twoPoints || extras.count == pointCount-2 else { return }
        let p = vm.project, rev = vm.revision, epoch = vm.documentEpoch, currentMode = mode
        failure = nil
        let token = UUID()
        generation = token
        job = Task { @MainActor in
            let worker = Task.detached(priority: .userInitiated) {
                try MotionTracking.prepare(sourceID: sourceID, targetID: target, seed: seed, mode: currentMode,
                                           secondSeed: other, maxGap: gap, extraSeeds:extras, rejectOne:robust,
                                           window:window, radii:radii, reseed:point, in: p)
            }
            defer { if token == generation { job = nil } }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await worker.value },
                                                                  onCancel: { worker.cancel() })
                guard !Task.isCancelled, token == generation else { return }
                guard epoch == vm.documentEpoch, rev == vm.revision, vm.project == p else {
                    throw MotionTracking.Problem.changed
                }
                proposal = Proposal(preview: result, source: p, epoch: epoch, revision: rev)
                index = result.samples.firstIndex(where: { $0.manual || $0.estimated }) ?? (result.samples.count - 1)
            } catch {
                guard !Task.isCancelled, token == generation else { return }
                failure = error.localizedDescription
            }
        }
    }

    private func apply(_ entry: Proposal) {
        guard entry.preview.window == range.window, range.enabled == (entry.preview.window != nil),
              entry.preview.requestedRadii == requestedRadii, entry.preview.reseed == reseed,
              entry.epoch == vm.documentEpoch, entry.revision == vm.revision, vm.project == entry.source,
              (try? entry.preview.project.reconcilingLiveRigEdit(from:entry.source)) == entry.preview.project,
              (try? ProjectFile.validate(entry.preview.project)) != nil else {
            reset(); failure = MotionTracking.Problem.changed.localizedDescription; return
        }
        vm.mutate(label: "运动跟踪 · " + mode.title, coalesce: 0) { $0 = entry.preview.project }
        vm.selectLayer(entry.preview.targetID)
        vm.scrub(to: entry.preview.samples.last?.time ?? 0)
        vm.showToast("已写入 \(entry.preview.samples.count) 张曝光的运动，可在时间轴编辑。")
        dismiss()
    }
}
