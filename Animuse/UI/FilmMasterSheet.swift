import SwiftUI
import AVKit
import UniformTypeIdentifiers

/// Scene and cut editor. Import and export are explicit user actions; the
/// same checked operations are used by AI review, keyboard input and menus.
@MainActor
struct FilmMasterSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Project
    @State private var epoch: UUID
    @State private var revision: Int
    @State private var source = 0
    @State private var extractFirst = 0
    @State private var extractLast = 0
    @State private var pairedLift = false
    @State private var liftSecondFirst = 0
    @State private var liftSecondLast = 0
    @State private var overwriteIn = 0
    @State private var moveBefore = 0
    @State private var insertBefore = 0
    @State private var insertSourceFirst = 0
    @State private var insertSourceLast = 0
    @State private var cursor = 0
    @State private var edit: FilmCutDraft?
    @State private var replacing: Int?
    @State private var importing = false
    @State private var task: Task<Void,Never>?
    @State private var token = UUID()
    @State private var problem: String?
    @State private var progress = 0.0
    @State private var sound = true
    @State private var half = false
    @State private var recover = false
    @State private var recoveredCut:BatchSliceCache.Event?
    @State private var output: BatchMovie?
    @State private var player: AVPlayer?
    @State private var clearing = false
    @State private var past: [FilmMaster?] = []
    @State private var future: [FilmMaster?] = []

    init(project:Project,epoch:UUID,revision:Int) {
        _draft = State(initialValue:project)
        _epoch = State(initialValue:epoch)
        _revision = State(initialValue:revision)
    }
    private var master: FilmMaster { draft.filmMaster ?? FilmMaster(fps:draft.fps,frameRateDenominator:draft.frameRateDenominator) }
    private var busy: Bool {
        task != nil || vm.isRecording || vm.exportTask != nil || vm.renderQueue.isRunning ||
        vm.speechTask != nil || vm.chatBusy || vm.isPlanning || vm.filmInstallationInProgress
    }
    private var stale: Bool { epoch != vm.documentEpoch || revision != vm.revision }
    private func resetPreview() {
        player?.pause(); player = nil; output = nil
        cursor = min(cursor,max(0,master.frames-1))
        source = min(source,master.sources.count)
    }
    private func update(_ project:Project) {
        past.append(draft.filmMaster)
        if past.count > 24 { past.removeFirst() }
        future.removeAll()
        draft = project; resetPreview()
    }
    private func change(_ operation:(inout Project)throws->Void) {
        do {
            var next = draft
            try operation(&next)
            update(next)
        } catch { problem = error.localizedDescription }
    }
    private func stop() {
        token = UUID(); task?.cancel(); task = nil
        player?.pause()
    }
    private func apply() {
        do {
            try vm.commitFilmMaster(draft.filmMaster,epoch:epoch,revision:revision)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
    private func stage(_ url:URL) {
        guard !busy, !stale else { problem = FilmMaster.Problem.stale.localizedDescription; return }
        let snapshot = draft, index = replacing, id = UUID()
        token = id; progress = 0
        task = Task { @MainActor in
            defer { if token == id { task = nil } }
            do {
                let next = try await NativeFilmMaster.stage(url:url,project:snapshot,replacing:index)
                guard token == id, !Task.isCancelled, !stale else { return }
                update(next)
                source = index ?? master.sources.count
            } catch { if token == id && !Task.isCancelled { problem = error.localizedDescription } }
        }
    }
    private func render() {
        guard !busy, !stale else { return }
        let snapshot = draft, id = UUID(), settings = BatchRenderSettings(includeAudio:sound,halfSize:half)
        let useRecovery = recover, recoveryScope = vm.docID ?? epoch.uuidString
        token = id; progress = 0; recoveredCut = nil; resetPreview()
        task = Task { @MainActor in
            defer { if token == id { task = nil } }
            do {
                let movie = try await NativeFilmMaster.render(project:snapshot,settings:settings,
                                                              directory:ProjectStore.exportsDirectory,
                                                              recoverCuts:useRecovery,recoveryDocument:recoveryScope,onCut:{ cut in
                    Task { @MainActor in if token == id { recoveredCut = cut } }
                }) { value in
                    Task { @MainActor in if token == id { progress = max(progress,value) } }
                }
                guard token == id, !Task.isCancelled, !stale else { return }
                output = movie; player = AVPlayer(url:movie.url)
            } catch { if token == id && !Task.isCancelled { problem = error.localizedDescription } }
        }
    }
    private func frames(_ id:Int) -> Int {
        if id == 0 { return (try? FilmMaster.sourceFrames(draft)) ?? 0 }
        return id > 0 && id <= master.sources.count ? master.sources[id-1].frames : 0
    }
    private func jump(_ frame:Int) {
        cursor = min(max(frame,0),max(0,master.frames-1))
        guard FrameClock.editingRates.contains(master.fps) else { return }
        player?.pause()
        player?.seek(to:CMTime(value:CMTimeValue(cursor * master.frameClock.denominator),timescale:CMTimeScale(master.frameClock.numerator)),
                     toleranceBefore:.zero,toleranceAfter:.zero)
    }
    private func create(slot:Int) {
        let title = master.cuts.last?.scene ?? "第一场"
        edit = .init(index:slot,cut:.init(source:source,start:0,count:frames(source),scene:title),adding:true)
    }

    var body: some View {
        NavigationStack {
            List {
                if stale { Text(FilmMaster.Problem.stale.localizedDescription).foregroundStyle(.orange) }
                if task != nil {
                    Section {
                        ProgressView(value:progress)
                        Button("停止处理",role:.cancel) { stop() }
                    }
                }
                Group {
                    overview
                    bins
                    cuts
                    delivery
                }.disabled(busy || stale)
            }
            .navigationTitle("母时间轴").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { stop(); dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("应用") { apply() }
                        .disabled(busy || stale || draft.filmMaster == vm.project.filmMaster)
                        .accessibilityIdentifier("master.apply")
                }
            }
            .sheet(item:$edit) { request in
                FilmCutInspector(request:request,available:frames(request.cut.source),
                                 candidateFrames:(0...master.sources.count).map { frames($0) }) { next in
                    var updated = draft
                    try updated.editFilmMaster { m in
                        if request.adding { m.cuts.insert(next,at:request.index) }
                        else { m.cuts[request.index] = next }
                    }
                    update(updated)
                } split: { offset in
                    var updated = draft
                    try updated.masterSplit(at:request.index,offset:offset)
                    update(updated)
                } slip: { amount in
                    guard !busy, !stale, master.cuts.indices.contains(request.index),
                          master.cuts[request.index] == request.cut else { throw FilmMaster.Problem.stale }
                    var updated = draft
                    try updated.masterSlip(at:request.index,by:amount)
                    update(updated)
                } picture: { source, start in
                    var updated = draft
                    try updated.masterReplacePicture(at:request.index,source:source,start:start)
                    let frame = master.cuts.prefix(request.index).reduce(0) { $0+$1.count }
                    _ = try FilmMaster.picture(project:updated,frame:frame)
                    update(updated)
                }
            }
            .fileImporter(isPresented:$importing,allowedContentTypes:[.data]) { result in
                switch result {
                case .success(let url): stage(url)
                case .failure(let error): problem = error.localizedDescription
                }
            }
            .alert("母时间轴",isPresented:Binding(get:{ problem != nil },set:{ if !$0 { problem = nil } })) {
                Button("好",role:.cancel) {}
            } message: { Text(problem ?? "") }
            .confirmationDialog("清除本草稿中的全部镜头和镜头源？",isPresented:$clearing) {
                Button("清除母时间轴",role:.destructive) { change { $0.filmMaster = nil } }
            }
        }
        .onAppear { vm.pause() }
        .onDisappear { stop() }
        .onChange(of:vm.documentEpoch) { _,_ in stop(); dismiss() }
        .interactiveDismissDisabled(task != nil || draft.filmMaster != vm.project.filmMaster)
    }

    private var overview: some View {
        Section {
            HStack {
                Text("\(master.cuts.count) 镜  ·  \(master.frames) 帧  ·  \(master.frameClock.label) fps")
                    .font(.headline.monospacedDigit()).accessibilityIdentifier("master.summary")
                Spacer()
                Button { if let prior = past.popLast() {
                    future.append(draft.filmMaster); draft.filmMaster = prior; resetPreview()
                }} label: { Image(systemName:"arrow.uturn.backward") }.disabled(past.isEmpty).accessibilityLabel("撤销剪辑")
                Button { if let next = future.popLast() {
                    past.append(draft.filmMaster); draft.filmMaster = next; resetPreview()
                }} label: { Image(systemName:"arrow.uturn.forward") }.disabled(future.isEmpty).accessibilityLabel("重做剪辑")
            }.buttonStyle(.borderless)
            if let location = master.index(at:cursor) {
                GeometryReader { geo in
                    HStack(spacing:0) {
                        ForEach(master.cuts.indices,id:\.self) { i in
                            let c = master.cuts[i]
                            Rectangle().fill(Color(hue:Double(c.pictureSource)*0.31 - floor(Double(c.pictureSource)*0.31),
                                                   saturation:0.62,brightness:i == location.cut ? 1 : 0.62))
                                .frame(width:geo.size.width * CGFloat(c.count) / CGFloat(max(1,master.frames)))
                                .overlay(Rectangle().stroke(Color.black.opacity(0.28),lineWidth:1))
                        }
                    }.clipShape(RoundedRectangle(cornerRadius:5))
                }.frame(height:24).accessibilityHidden(true)
                Slider(value:Binding(get:{Double(cursor)},set:{jump(Int($0.rounded()))}),
                       in:0...Double(max(1,master.frames-1)),step:1)
                    .disabled(master.frames <= 1).accessibilityLabel("母版帧号")
                HStack {
                    Button { jump(cursor-1) } label: { Image(systemName:"backward.frame") }.disabled(cursor==0)
                    Spacer()
                    Text("第 \(cursor) 帧 · 镜\(location.cut+1) · 源\(location.source) 第 \(location.frame) 帧")
                        .font(.caption.monospacedDigit())
                    Spacer()
                    Button { jump(cursor+1) } label: { Image(systemName:"forward.frame") }.disabled(cursor+1 == master.frames)
                }.buttonStyle(.borderless)
            }
        } footer: { Text("剪辑不改源帧。应用后随工程保存，可整体撤销。导出后拖动滑块可逐帧检查成片。") }
    }

    private var bins: some View {
        Section {
            Picker("待插入",selection:$source) {
                Text("源0 · 当前时间线 · \(frames(0)) 帧").tag(0)
                ForEach(master.sources.indices,id:\.self) { i in
                    let info = master.sources[i]
                    Text("源\(i+1) · \(info.name) · \(info.frames) 帧").tag(i+1)
                }
            }
            Button { replacing = nil; importing = true } label: {
                Label("添加工程包…",systemImage:"doc.badge.plus")
            }.accessibilityIdentifier("master.import")
            if source > 0 {
                Button("更换源\(source) 的版本…") { replacing = source; importing = true }
                    .disabled(FilmMaster.isLiftGap(master.sources[source-1],in:draft))
                Button("移除未使用的源\(source)",role:.destructive) {
                    let id = source
                    change { try $0.masterDropSource(id) }
                }.disabled(master.cuts.contains { $0.source == source || $0.pictureSource == source || $0.soundSource == source })
            }
            Button { create(slot:master.cuts.count) } label: {
                Label("追加源\(source) 的镜头",systemImage:"plus.circle")
            }.disabled(frames(source) == 0).accessibilityIdentifier("master.append")
        } header: { Text("镜头源") } footer: {
            Text("仅选择相同画布与帧率的单镜头 .animuse-pack。镜头包及声音将完整嵌入工程，分享工程会一同分享。上限 64 个，合计 96 MiB。")
        }
    }

    private var cuts: some View {
        Section("剪辑顺序 · 点按镜头调整画面和声音") {
            ForEach(master.cuts.indices,id:\.self) { i in
                row(i,master.cuts[i])
            }
            .onMove { indices, destination in
                change { p in try p.editFilmMaster { $0.cuts.move(fromOffsets:indices,toOffset:destination) } }
            }
            if master.frames > 0 {
                DisclosureGroup("编辑帧段 · 删除、留黑、覆盖和移段") {
                    HStack {
                        TextField("起始帧",value:$extractFirst,format:.number.grouping(.never))
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("master.extract.first")
                        Button("用播放头") { extractFirst = cursor }.buttonStyle(.borderless)
                    }
                    HStack {
                        TextField("结束帧",value:$extractLast,format:.number.grouping(.never))
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("master.extract.last")
                        Button("用播放头") { extractLast = cursor }.buttonStyle(.borderless)
                    }
                    let valid = extractFirst >= 0 && extractFirst <= extractLast && extractLast < master.frames
                    if valid {
                        Text("含首尾：第 \(extractFirst)–\(extractLast) 帧。仅波纹删除会让后段提前。")
                            .font(.caption)
                    }
                    Button("从草稿删除并接合") {
                        guard valid else { return }
                        var next = draft
                        do {
                            try next.masterExtract(extractFirst..<(extractLast+1))
                            update(next)
                            jump(extractFirst)
                        } catch { problem = error.localizedDescription }
                    }
                    .disabled(!valid || (extractFirst == 0 && extractLast == master.frames-1))
                    .accessibilityIdentifier("master.extract")
                    Divider()
                    HStack {
                        Text("待用声画源\(source) · 入点")
                        TextField("源入点",value:$overwriteIn,format:.number.grouping(.never))
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("master.overwrite.in")
                    }
                    Button("在草稿覆盖声画 · 不改片长") {
                        guard valid else { return }
                        let first = extractFirst, to = extractLast
                        let staged = source, offset = overwriteIn
                        var next = draft
                        do {
                            try next.masterOverwrite(first..<(to+1),source:staged,start:offset)
                            update(next); jump(first)
                        } catch { problem = error.localizedDescription }
                    }
                    .disabled(!valid || overwriteIn < 0 || overwriteIn >= frames(source))
                    .accessibilityIdentifier("master.overwrite")
                    Text("沿用上方已选的镜头源。需有已发布声音及足够帧数；覆盖区外不变。")
                        .font(.caption)
                    Divider()
                    HStack {
                        TextField("移动到原第几帧前",value:$moveBefore,format:.number.grouping(.never))
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("master.relocate.before")
                        Button("用播放头") { moveBefore = cursor }.buttonStyle(.borderless)
                    }
                    Button("在草稿移段 · 不改片长") {
                        guard valid else { return }
                        var next = draft
                        do {
                            try next.masterRelocate(extractFirst..<(extractLast+1),before:moveBefore)
                            let placed = StudioMasterRelocate.target(extractFirst,extractLast,moveBefore)
                            update(next); jump(placed)
                        } catch { problem = error.localizedDescription }
                    }
                    .disabled(!valid || !(0...master.frames).contains(moveBefore) ||
                              (moveBefore >= extractFirst && moveBefore <= extractLast+1))
                    .accessibilityIdentifier("master.relocate")
                    Text("落点使用修改前的母片帧号。输入总帧数可移动到片尾。只在安全切点移动，片长不变。")
                        .font(.caption)
                    Divider()
                    Toggle("一起留黑第二段",isOn:$pairedLift)
                        .accessibilityIdentifier("master.lift.pair")
                    if pairedLift {
                        HStack {
                            TextField("第二段起始帧",value:$liftSecondFirst,format:.number.grouping(.never))
                                .keyboardType(.numberPad).accessibilityIdentifier("master.lift.secondFirst")
                            Button("用播放头") { liftSecondFirst = cursor }.buttonStyle(.borderless)
                        }
                        HStack {
                            TextField("第二段结束帧",value:$liftSecondLast,format:.number.grouping(.never))
                                .keyboardType(.numberPad).accessibilityIdentifier("master.lift.secondLast")
                            Button("用播放头") { liftSecondLast = cursor }.buttonStyle(.borderless)
                        }
                        Text("两个选段须按先后排列，中间至少保留一帧。作为一次修改，可一起撤销。")
                            .font(.caption)
                    }
                    let secondOK = !pairedLift || (valid && extractLast+1 < liftSecondFirst &&
                                                   liftSecondFirst <= liftSecondLast && liftSecondLast < master.frames)
                    Button(pairedLift ? "同时提取两段并留黑" : "提取并留黑 · 不改片长") {
                        guard valid, secondOK else { return }
                        var next = draft, spans = [extractFirst..<(extractLast+1)]
                        if pairedLift { spans.append(liftSecondFirst..<(liftSecondLast+1)) }
                        do {
                            try next.masterLift(spans)
                            update(next); jump(extractFirst)
                        } catch { problem = error.localizedDescription }
                    }
                    .disabled(!valid || !secondOK).accessibilityIdentifier("master.lift")
                    Text("选段变为纯黑和静音，其他画面、声音及片长保持。第一次会占用一个可复用的黑场源位。")
                        .font(.caption)
                    Text("保留原素材。影响保留段的跨镜声音或淡化时会拒绝。正式应用前可在母片草稿内撤销。")
                        .font(.caption)
                }
            }
            if master.frames > 0 {
                DisclosureGroup("插入一段同步声画") {
                    HStack {
                        TextField("插在原第几帧前",value:$insertBefore,format:.number.grouping(.never))
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("master.insertSpan.before")
                        Button("用播放头") { insertBefore = cursor }.buttonStyle(.borderless)
                    }
                    HStack {
                        Text("源\(source)")
                        TextField("起始帧",value:$insertSourceFirst,format:.number.grouping(.never))
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("master.insertSpan.first")
                        TextField("最后一帧",value:$insertSourceLast,format:.number.grouping(.never))
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("master.insertSpan.last")
                    }
                    let ready = (0...master.frames).contains(insertBefore) &&
                        insertSourceFirst >= 0 && insertSourceFirst <= insertSourceLast && insertSourceLast < frames(source)
                    if ready { Text("增加 \(insertSourceLast-insertSourceFirst+1) 帧。原片全部保留。").font(.caption) }
                    Button("在草稿插入声画") {
                        guard ready else { return }
                        var next = draft
                        do {
                            try next.masterInsertSpan(before:insertBefore,source:source,range:insertSourceFirst..<(insertSourceLast+1))
                            update(next); jump(insertBefore)
                        } catch { problem = error.localizedDescription }
                    }.disabled(!ready).accessibilityIdentifier("master.insertSpan")
                    Text("使用上方已选的有声源，含首尾。插入位置是原母片的帧号；输入总帧数可接到片尾。")
                        .font(.caption)
                }
            }
            if draft.filmMaster != nil {
                Button("清除母时间轴…",role:.destructive) { clearing = true }
            }
        }
    }
    private func row(_ i:Int,_ cut:FilmMaster.Cut) -> some View {
        let start = master.cuts.prefix(i).reduce(0) { $0 + $1.count }
        return HStack {
            Button {
                jump(start); edit = .init(index:i,cut:cut,adding:false)
            } label: {
                VStack(alignment:.leading,spacing:5) {
                    Text("镜\(i+1) · \(cut.scene)").font(.headline)
                    Text("母版 \(start)–\(start+cut.count-1)  ←  源\(cut.pictureSource) 第 \(cut.pictureStart)–\(cut.pictureStart+cut.count-1) 帧")
                    if cut.pictureTake != nil || cut.soundTake != nil {
                        Text("声音源\(cut.soundSource) · 入点 \(cut.soundStart) 帧").font(.caption)
                    }
                    Text("先入 \(cut.lead) · 延出 \(cut.tail) · 音量 \(Int((cut.gain*100).rounded()))%")
                        .foregroundStyle(.secondary)
                }.font(.caption.monospacedDigit())
            }.buttonStyle(.borderless).accessibilityIdentifier("master.cut.\(i)")
            Spacer()
            Menu {
                Button("在此之前插入源\(source)") { create(slot:i) }
                Button("复制到下一镜") { change { try $0.masterDuplicate(at:i,to:i+1) } }
                Button("上移一镜") { change { try $0.masterMove(from:i,to:i-1) } }.disabled(i == 0)
                Button("下移一镜") { change { try $0.masterMove(from:i,to:i+1) } }.disabled(i+1 == master.cuts.count)
                Button("整场前移") { change { try $0.masterMoveScene(at:i,direction:-1) } }
                Button("整场后移") { change { try $0.masterMoveScene(at:i,direction:1) } }
                Button("移除镜头",role:.destructive) { change { try $0.masterRemove(at:i) } }
            } label: { Image(systemName:"ellipsis.circle").frame(width:40,height:44) }
            .accessibilityLabel("镜\(i+1) 更多操作")
        }
    }

    private var delivery: some View {
        Section {
            Toggle("包含声音",isOn:$sound)
            Toggle("半尺寸",isOn:$half)
            Toggle("保留已验镜头，可恢复导出",isOn:$recover).accessibilityIdentifier("master.recoverCuts")
            if let cut = recoveredCut {
                Text("已验证 \(cut.completed)/\(cut.total) 镜 · 已复用 \(cut.reused) 镜")
                    .font(.caption.monospacedDigit())
                    .accessibilityIdentifier("master.recoveredCuts")
            }
            if recover {
                if master.frames > 0 {
                    let label = "\(master.frameClock.label) fps · \(master.frames) 帧"
                    let samples = StudioEditorial.masterRecoverySample(master.frames,in:master)
                    Text(sound ? label+" · 48 kHz 对应 \(samples) 个样本/声道" : label+" · 无声输出")
                        .font(.caption.monospacedDigit()).accessibilityIdentifier("master.recoveryClock")
                }
                Text("中断后使用相同草稿、声音与尺寸重新导出。重新打开时，须先恢复相同的已保存草稿；未保存的编辑可能无法续导。")
                    .font(.caption)
            }
            Button { render() } label: { Label("将当前草稿导出为 MP4",systemImage:"film") }
                .disabled(master.cuts.isEmpty).accessibilityIdentifier("master.export")
            if let movie = output, let player {
                VideoPlayer(player:player).frame(minHeight:190)
                ShareLink(item:movie.url) { Label("分享成片 · \(movie.spec.frames) 帧",systemImage:"square.and.arrow.up") }
            }
        } header: { Text("输出") } footer: {
            Text("仅此处导出整片，普通时间轴导出仍是当前单镜。渲染时请保持前台。导出不等于应用草稿。")
        }
    }
}

private struct FilmCutDraft: Identifiable {
    let id = UUID()
    let index:Int
    var cut:FilmMaster.Cut
    let adding:Bool
}

@MainActor
private struct FilmCutInspector: View {
    @Environment(\.dismiss) private var dismiss
    let request:FilmCutDraft
    let available:Int
    let candidateFrames:[Int]
    let apply:(FilmMaster.Cut)throws->Void
    let split:(Int)throws->Void
    let slip:(Int)throws->Void
    let picture:(Int,Int)throws->Void
    @State private var slipFrames = 1
    @State private var later = true
    @State private var cut:FilmMaster.Cut
    @State private var offset:Int
    @State private var pictureSource:Int
    @State private var pictureStart:Int
    @State private var issue:String?
    init(request:FilmCutDraft,available:Int,candidateFrames:[Int],
         apply:@escaping(FilmMaster.Cut)throws->Void,split:@escaping(Int)throws->Void,
         slip:@escaping(Int)throws->Void,picture:@escaping(Int,Int)throws->Void) {
        self.request = request; self.available = available; self.candidateFrames = candidateFrames
        self.apply = apply; self.split = split; self.slip = slip; self.picture = picture
        _cut = State(initialValue:request.cut)
        _offset = State(initialValue:max(1,request.cut.count/2))
        _pictureSource = State(initialValue:request.cut.pictureSource)
        _pictureStart = State(initialValue:request.cut.pictureStart)
    }
    private var pictureAllowed:Bool {
        guard cut == request.cut, candidateFrames.indices.contains(pictureSource),
              pictureStart >= 0 && pictureStart < candidateFrames[pictureSource],
              cut.count <= candidateFrames[pictureSource]-pictureStart else { return false }
        return pictureSource != cut.pictureSource || pictureStart != cut.pictureStart
    }
    private func field(_ title:String,_ value: Binding<Int>) -> some View {
        HStack {
            Text(title)
            TextField(title,value:value,format:.number.grouping(.never))
                .multilineTextAlignment(.trailing).keyboardType(.numberPad).monospacedDigit()
        }
    }
    private func submit(_ action:()throws->Void) {
        do { try action(); dismiss() } catch { issue = error.localizedDescription }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("原源\(cut.source) · 第 0–\(max(0,available-1)) 帧") {
                    if cut.pictureTake != nil {
                        Text("画面源\(cut.pictureSource) · 入点 \(cut.pictureStart) 帧。").font(.caption)
                    }
                    if cut.soundTake != nil {
                        Text("声音源\(cut.soundSource) · 入点 \(cut.soundStart) 帧。").font(.caption)
                    }
                    if cut.pictureTake != nil || cut.soundTake != nil {
                        Text("修改原源入点时，画面和声音仍按各自偏移对齐。").font(.caption)
                    }
                    TextField("场次名",text:$cut.scene)
                    field("入点帧",$cut.start)
                    field("帧数",$cut.count)
                    if (0..<available).contains(cut.start),cut.count>0,cut.count <= available-cut.start {
                        Text("含首尾：第 \(cut.start)–\(cut.start+cut.count-1) 帧").font(.footnote)
                    }
                }
                Section {
                    Slider(value:$cut.gain,in:0...2,step:0.01) { Text("增益") }
                    Text("音量 \(Int((cut.gain*100).rounded()))% · 0 为静音")
                    field("先入 J（帧）",$cut.lead); field("延出 L（帧）",$cut.tail)
                    field("淡入（帧）",$cut.fadeIn); field("淡出（帧）",$cut.fadeOut)
                } header: { Text("跨镜声音") } footer: {
                    Text("先入和延出使用画面之外的源声音，在整片首尾裁断。重叠声道在 48 kHz 相加，过载会削波。")
                }
                if !request.adding {
                    Section("滑动素材 · 固定剪辑点") {
                        Picker("源入点",selection:$later) {
                            Text("前移").tag(false)
                            Text("后移").tag(true)
                        }.pickerStyle(.segmented)
                        field("滑动帧数",$slipFrames)
                        if (1...1200).contains(slipFrames) {
                            let delta = later ? slipFrames : -slipFrames
                            Text("画面入点 \(request.cut.pictureStart) → \(request.cut.pictureStart+delta)，声音入点 \(request.cut.soundStart) → \(request.cut.soundStart+delta)")
                                .font(.caption.monospacedDigit())
                        }
                        Button("在草稿中同步滑动声画") {
                            submit { try slip(later ? slipFrames : -slipFrames) }
                        }
                        .disabled(cut != request.cut || !(1...1200).contains(slipFrames))
                        .accessibilityIdentifier("master.cut.slip")
                        Text("先存好其他修改。可滑动 1–1200 帧，保留镜长、先入/延出与相邻镜头。源余量不足时不修改。").font(.caption)
                    }
                    Section("仅换画面 · 保留原声音") {
                        Picker("备选画面源",selection:$pictureSource) {
                            ForEach(candidateFrames.indices,id:\.self) { source in
                                Text("源\(source) · \(candidateFrames[source]) 帧").tag(source)
                            }
                        }
                        field("画面入点（帧）",$pictureStart)
                        Button("仅在草稿中换画面") { submit { try picture(pictureSource,pictureStart) } }
                            .disabled(!pictureAllowed)
                            .accessibilityIdentifier("master.cut.replacePicture")
                        Text("先保存其他修改。备选至少够整镜，原声及跨镜声音不受影响。").font(.caption)
                    }
                }
                if !request.adding && request.cut.count > 1 {
                    Section("分割 · 左镜保留帧数") {
                        field("切点偏移",$offset)
                        Button("在此分割") { submit { try split(offset) } }
                            .disabled(cut != request.cut || offset < 1 || offset >= cut.count)
                            .accessibilityIdentifier("master.split")
                        Text("先保存其他修改。分割不改变声音；请避开淡入、淡出区间。").font(.caption)
                    }
                }
            }
            .navigationTitle(request.adding ? "插入镜头" : "镜\(request.index+1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("存入草稿") { submit { try apply(cut) } }
                        .disabled(!request.adding && cut == request.cut)
                        .accessibilityIdentifier("master.cut.save")
                }
            }
            .alert("检查剪辑参数",isPresented:Binding(get:{issue != nil},set:{if !$0 {issue=nil}})) {
                Button("好",role:.cancel) {}
            } message: { Text(issue ?? "") }
        }
    }
}
