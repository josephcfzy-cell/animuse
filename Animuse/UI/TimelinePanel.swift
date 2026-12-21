import SwiftUI

struct TimelinePanel: View {
    @EnvironmentObject var vm: AppModel
    typealias Row = TimelineChannel
    typealias KeySel = TimelineKey

    @State private var primary: KeySel?
    @State private var filter = TimelineEditing.Filter.all
    @State private var adding = false
    @State private var rulerDragging = false
    @State private var grabbedFlag = false
    @State private var showCurve = false
    @State private var graph: TimelineGraphDraft?
    @State private var ripple = false
    @State private var production = false
    @State private var previewCacheSettings = false
    private struct HoldPrompt {
        let id: UUID
        let name: String
        let range: Project.PreviewRange
        let epoch: UUID
        let revision: Int
    }
    @State private var holdPrompt: HoldPrompt?
    @State private var sequence = false
    @State private var columns = false
    @State private var mergedIndex:[TimelineEditing.MergedColumn] = []
    @State private var curves: CurveSession?
    @State private var curveGroup: String?
    @GestureState private var drag: DragPreview? = nil

    private struct DragPreview {
        let ref: KeySel
        let delta: Double
    }

    private func lanes(in project: Project, for name: String?) -> [Row] {
        if let name, let group = project.curveGroups?.first(where: { $0.name == name }) {
            return CurveStudio.restore(group, in: project).lanes.map(\.row)
        }
        return TimelineEditing.channels(in: project, filter: filter,
                                        boneID: vm.selection.boneID, layerID: vm.selection.layerID)
    }

    private var rows: [Row] { lanes(in: vm.project, for: curveGroup) }

    private func openCurves() {
        curves = vm.startCurves(rows: rows, group: curveGroup)
    }
    private func installCurves(_ session: CurveSession) throws {
        let name = session.state.name
        try vm.commitCurves(session, visible: lanes(in: session.state.project, for: name))
        primary = nil
        curveGroup = name
    }

    private var selected: KeySel? {
        if let primary, vm.selectedKeys.contains(primary) { return primary }
        return vm.selectedKeys.first
    }

    var body: some View {
        let browser = vm.currentTrackBrowser
        let lanes = browser == nil ? rows : []
        let stage = browser == nil ? vm.project.layers.filter { layer in
            curveGroup == nil && layer.stageLane != nil && (filter == .all || (filter == .focused && layer.id == vm.selection.layerID))
        } : []
        return VStack(spacing: 0) {
            if let browser {
                TimelineFinderPanel(session:browser)
                    .id(browser.id)
            } else {
            transport
            GeometryReader { geo in
                let labelW: CGFloat = 120
                // Keep late keyframes and markers reachable on a narrow iPhone.
                let trackWidth = max(1, geo.size.width - labelW - 8)
                let pps = trackWidth / CGFloat(max(0.25, vm.project.duration))
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        filterMenu.frame(width: labelW, alignment: .leading)
                        ruler(pps: Double(pps))
                    }
                    Divider2()
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(stage) { layer in
                                StageLaneStrip(layer: layer, labelWidth: labelW, pointsPerSecond: pps)
                            }
                            if vm.mergedTimeline && !lanes.isEmpty {
                                HStack(spacing:0) {
                                    Text("合并 · \(lanes.count) 轨").font(.caption).frame(width:labelW)
                                    mergedTrack(lanes,pps:Double(pps)).frame(height:32).padding(.trailing,8)
                                }
                                Divider2()
                            }
                            ForEach(vm.mergedTimeline ? [] : lanes) { row in
                                HStack(spacing: 0) {
                                    label(row).frame(width: labelW).frame(height: 32)
                                    track(row, pps: Double(pps)).frame(height: 32).padding(.trailing, 8)
                                }
                                Divider2()
                            }
                            if curveGroup == nil, let wave = vm.waveform, !wave.isEmpty {
                                HStack(spacing: 0) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "waveform").font(.caption2).foregroundStyle(Theme.green)
                                        Text(vm.project.audio?.displayName ?? "音轨").font(.caption2).foregroundStyle(Theme.text).lineLimit(1)
                                    }
                                    .frame(width: labelW)
                                    WaveformStrip(wave: wave, playhead: vm.currentTime / max(0.01, vm.project.duration)).frame(height: 26).padding(.trailing, 8)
                                }
                                Divider2()
                            }
                            if lanes.isEmpty && stage.isEmpty {
                                Text(curveGroup == nil && filter == .all ? "还没有关键帧。拖动骨骼或滑块，或让 AI 生成动作。" : "此筛选内没有动画轨道。可切换为全部或记录姿势。")
                                    .font(.caption).foregroundStyle(Theme.secondary).padding()
                            }
                        }
                    }
                }
            }
            }
        }
        .confirmationDialog("区间定姿",isPresented:Binding(get:{ holdPrompt != nil },set:{ if !$0 { holdPrompt = nil } }),
                            titleVisibility:.visible,presenting:holdPrompt) { request in
            Button("按首帧覆盖区间动作",role:.destructive) {
                guard request.epoch == vm.documentEpoch, request.revision == vm.revision else {
                    vm.showToast("工程已变更，请重新选择区间",error:true); return
                }
                vm.holdPose(request.id,frames:request.range)
            }.accessibilityIdentifier("timeline.hold.confirm")
            Button("取消",role:.cancel) { }
        } message: { request in
            Text("将「\(request.name)」所在角色的 \(request.range.label) 设为该区间首帧姿势，包含区间内的帧间键。下一帧恢复原动作，可撤销。")
        }
        .onChange(of:vm.mergedTimeline) { _,_ in clearSelection() }
        .onChange(of: filter) { _, _ in clearSelection() }
        .onChange(of: vm.selection) { _, _ in
            if curveGroup == nil && filter == .focused { clearSelection() }
        }
        .onChange(of: vm.project.curveGroups) { _, updated in
            guard let name = curveGroup else { return }
            if updated?.contains(where: { $0.name == name }) != true { curveGroup = nil; clearSelection() }
            else {
                let visible = Set(rows)
                vm.selectedKeys = vm.selectedKeys.filter { visible.contains($0.row) }
            }
        }
        .sheet(item: $curves) { session in
            CurveStudioSheet(session: session, time: vm.currentTime, commit: installCurves)
        }
        .onDisappear { clearSelection() }
        .sheet(isPresented: $previewCacheSettings) {
            PreviewFrameSettings().environmentObject(vm)
        }
        .sheet(isPresented: $production) {
            ProductionTimelineSheet(project:vm.project,time:vm.currentTime)
                .environmentObject(vm)
        }
        .sheet(isPresented: $sequence) {
            SequenceLayerSheet(project:vm.project,epoch:vm.documentEpoch,revision:vm.revision,
                               selected:vm.selection.layerID,frame:cursor)
                .environmentObject(vm)
        }
        .sheet(isPresented: $columns) {
            TimelineColumnSheet(project:vm.project, epoch:vm.documentEpoch, revision:vm.revision,
                                frame:cursor, bone:vm.selection.boneID, layer:vm.selection.layerID)
                .environmentObject(vm)
        }
        .sheet(isPresented: $ripple) {
            let t = vm.currentTime * vm.project.frameRate
            TimelineRippleSheet(frame: Int(exactly: t.rounded()) ?? 0)
                .environmentObject(vm)
        }
        .sheet(item: $graph) { draft in
            TimelineGraphEditor(draft: draft) { value in
                vm.commitTimelineValue(value, ref: draft.ref, original: draft.original)
            }
        }
    }

    private func clearSelection() {
        primary = nil
        vm.selectedKeys = []
    }

    private var filterMenu: some View {
        Menu {
            Button {
                clearSelection()
                vm.pause()
                vm.showTrackBrowser(.init())
            } label: {
                Label("检索全部轨道…",systemImage:"magnifyingglass")
            }.accessibilityIdentifier("timeline.finder")
            Toggle("合并显示筛选内通道",isOn:$vm.mergedTimeline)
                .accessibilityIdentifier("timeline.merge")
            Section("轨道筛选") {
                ForEach(TimelineEditing.Filter.allCases, id: \.self) { item in
                    Button {
                        curveGroup = nil; filter = item; clearSelection()
                    } label: {
                        if curveGroup == nil && filter == item { Label(item.rawValue, systemImage: "checkmark") }
                        else { Text(item.rawValue) }
                    }
                }
            }
            if let groups = vm.project.curveGroups, !groups.isEmpty {
                Section("我的轨道组") {
                    ForEach(groups) { group in
                        Button {
                            let live = CurveStudio.restore(group, in: vm.project)
                            curveGroup = group.name
                            primary = nil; vm.selectedKeys = live.selected
                            if live.lostTracks > 0 { vm.showToast("旧组中有 \(live.lostTracks) 条轨道不再可用") }
                        } label: {
                            if curveGroup == group.name { Label(group.name, systemImage: "checkmark") }
                            else { Text(group.name) }
                        }
                    }
                }
            }
            Button("管理轨道组…") { openCurves() }
        } label: {
            Label(curveGroup ?? filter.rawValue, systemImage: "line.3.horizontal.decrease.circle")
                .font(.caption).lineLimit(1).foregroundStyle(curveGroup == nil && filter == .all ? Theme.secondary : Theme.accent)
                .padding(.leading, 8).frame(minHeight: 28)
        }
        .accessibilityLabel("轨道筛选，\(curveGroup ?? filter.rawValue)")
        .accessibilityIdentifier("timeline.filter")
    }

    private func savePose(_ scope: TimelineEditing.FreezeScope) {
        // Explicit commands can target more than the currently filtered rows.
        // Keep the filter, but never leave destructive hidden selections.
        vm.freezeTimeline(scope)
        let visible = Set(rows)
        vm.selectedKeys = vm.selectedKeys.filter { visible.contains($0.row) }
        primary = nil
    }

    private var timelineMenu: some View {
        Menu {
            Button {
                vm.pause(); sequence = true
            } label: {
                Label("图层时间序列器…",systemImage:"rectangle.stack.badge.play")
            }.disabled(vm.project.layers.isEmpty).accessibilityIdentifier("timeline.sequence")
            Button {
                vm.pause(); columns = true
            } label: {
                Label("多轨键列编辑…",systemImage:"rectangle.split.3x3")
            }.accessibilityIdentifier("timeline.columns")
            Button {
                vm.pause()
                ripple = true
            } label: {
                Label("全片波纹编辑…", systemImage: "arrow.left.and.right")
            }
            .accessibilityIdentifier("timeline.ripple")
            Button { openCurves() } label: {
                Label("多轨曲线与轨道组…", systemImage: "chart.xyaxis.line")
            }
            .accessibilityIdentifier("timeline.curves")
            Section("记录当前姿势 · 不延长片长") {
                Toggle("自动冻结 · 同一角色",isOn:Binding(
                    get:{ vm.project.autoFreezePoses == true }, set:{ vm.setAutoFreezePoses($0) }
                )).accessibilityIdentifier("timeline.autoFreeze")
                if let b = vm.selectedBone, let area = vm.project.previewRange, area.first < area.last {
                    Button("区间定姿：\(b.name) · \(area.label)…") {
                        vm.pause()
                        holdPrompt = .init(id:b.id,name:b.name,range:area,epoch:vm.documentEpoch,revision:vm.revision)
                    }.accessibilityIdentifier("timeline.hold")
                } else {
                    Button("区间定姿 · 先选骨骼和预览区间") { }.disabled(true)
                }
                Button("全部骨骼") { savePose(.allBones) }
                    .disabled(vm.project.bones.isEmpty)
                    .accessibilityIdentifier("timeline.freeze.allBones")
                if let b = vm.selectedBone {
                    Button("选中骨骼：\(b.name)") { savePose(.bone(b.id)) }
                        .accessibilityIdentifier("timeline.freeze.bone")
                }
                if let l = vm.selectedLayer {
                    Button("选中图层：\(l.name)") { savePose(.layer(l.id)) }
                        .accessibilityIdentifier("timeline.freeze.layer")
                }
                Button("相机位置与变焦") { savePose(.camera) }
                    .accessibilityIdentifier("timeline.freeze.camera")
            }
            Section("仅作用于筛选内的轨道") {
                Menu("跳转到色标键") {
                    Picker("色标",selection:$vm.deskLayout.colorJump) {
                        ForEach(EditorDesk.ColorJump.allCases,id:\.self) { color in Text(color.title).tag(color) }
                    }
                    Button("上一个") { vm.jumpDeskColor(rows:rows,forward:false) }
                    Button("下一个") { vm.jumpDeskColor(rows:rows,forward:true) }
                }
                Button("选择当前时刻的全部关键帧") {
                    primary = nil
                    vm.selectTimelineColumn(rows: rows)
                }
                Button("清空选择") { clearSelection() }.disabled(vm.selectedKeys.isEmpty)
                Toggle("多选关键帧", isOn: $adding)
            }
            if let key = selected {
                Section("编辑标记") {
                    Menu("选中关键帧颜色") {
                        ForEach(Keyframe.EditorialLabel.allCases, id: \.self) { color in
                            Button(color.title) { vm.labelTimelineKeys(color) }
                                .accessibilityIdentifier("timeline.color." + color.rawValue)
                        }
                        Button("清除颜色") { vm.labelTimelineKeys(nil) }
                    }.accessibilityIdentifier("timeline.color")
                    if let channel = key.row.track(in: vm.project), TimelineEditing.canMute(key.row,in:vm.project) {
                        Button(channel.isMuted ? "恢复当前动画通道" : "静音当前动画通道") {
                            vm.setTimelineMute(!channel.isMuted, row: key.row)
                        }.accessibilityIdentifier("timeline.channelMute")
                    }
                }
            }
        } label: {
            Image(systemName: "key.fill").frame(width: 32, height: 36)
        }
        .accessibilityLabel("记录姿势与关键帧选择")
        .accessibilityIdentifier("timeline.keys")
    }

    private var transport: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                timelineMenu
                Button { vm.jumpTimeline(rows: rows, forward: false) } label: {
                    Image(systemName: "chevron.left.to.line").frame(width: 28, height: 36)
                }.accessibilityLabel("上一关键帧").accessibilityIdentifier("timeline.previous")
                Button { vm.togglePlay() } label: {
                    Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 30, height: 36)
                }.accessibilityLabel(vm.isPlaying ? "暂停" : "播放")
                Button { vm.jumpTimeline(rows: rows, forward: true) } label: {
                    Image(systemName: "chevron.right.to.line").frame(width: 28, height: 36)
                }.accessibilityLabel("下一关键帧").accessibilityIdentifier("timeline.next")
                Button { adding.toggle() } label: {
                    Image(systemName: adding ? "checkmark.circle.fill" : "checkmark.circle")
                        .foregroundStyle(adding ? Theme.accent : Theme.secondary).frame(width: 30, height: 36)
                }
                .accessibilityLabel("多选关键帧").accessibilityValue(adding ? "开启" : "关闭")
                .accessibilityIdentifier("timeline.multiselect")
                Text(vm.frameLabel).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
                    .accessibilityIdentifier("timeline.time")
                if let sel = selected, let k = keys(sel.row).first(where: { $0.id == sel.keyID }) {
                    selectedKeyBar(sel, key: k)
                }
                playbackTools
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 8).frame(minHeight: 40)
        }
        .accessibilityIdentifier("timeline.transport")
    }

    private var lastFrame: Int {
        max(0,(vm.project.frameClock.count(seconds:vm.project.duration) ?? 1)-1)
    }
    private var cursor: Int {
        min(lastFrame,max(0,Int(exactly:floor(vm.currentTime * vm.project.frameRate+1e-7)) ?? 0))
    }
    private var workArea: some View {
        let area = vm.project.previewRange
        let frame = cursor
        return Menu {
            Button("预览帧缓存…") { previewCacheSettings = true }
                .accessibilityIdentifier("timeline.previewCache")
            Section("预览：\(area?.label ?? "全片") · 含首尾") {
                Button("入点设为第 \(frame) 帧") {
                    vm.setTimelinePreview(.init(first:frame,last:max(frame,area?.last ?? lastFrame)),loop:vm.project.loop)
                }.accessibilityIdentifier("timeline.range.in")
                Button("出点设为第 \(frame) 帧") {
                    vm.setTimelinePreview(.init(first:min(area?.first ?? 0,frame),last:frame),loop:vm.project.loop)
                }.accessibilityIdentifier("timeline.range.out")
                if let range = area {
                    Button("定位入点") { vm.pause(); vm.scrub(to:vm.project.frameClock.seconds(range.first)) }
                    Button("定位出点") { vm.pause(); vm.scrub(to:vm.project.frameClock.seconds(range.last)) }
                    Button("恢复全片预览") { vm.setTimelinePreview(nil,loop:vm.project.loop) }
                        .accessibilityIdentifier("timeline.range.full")
                }
            }
        } label: {
            Label(area?.label ?? "预览区间",systemImage:"arrow.left.and.right.square")
                .font(.caption.monospacedDigit()).foregroundStyle(area == nil ? Theme.secondary : Theme.accent)
        }.accessibilityIdentifier("timeline.range")
    }
    private func rateChoice(_ clock: FrameClock) -> some View {
        let name = clock.denominator == 1 ? clock.display : clock.display + " · " + clock.label
        return Button {
            vm.setTimelineClock(clock)
        } label: {
            if clock == vm.project.frameClock { Label(name,systemImage:"checkmark") }
            else { Text(name) }
        }
        .accessibilityIdentifier("timeline.rate.\(clock.numerator).\(clock.denominator)")
    }

    private var playbackTools: some View {
        Group {
            workArea
            Button { vm.pause(); vm.scrub(to: 0) } label: { Image(systemName: "backward.end") }.accessibilityLabel("回到起点")
            Button { vm.toggleZeroFrame() } label: { Image(systemName: "0.circle") }
                .accessibilityLabel("切换零帧").accessibilityIdentifier("timeline.toggleZero")
                .help("在零帧和刚才的位置之间切换")
            Button { vm.stepFrames(-1) } label: { Image(systemName: "backward.frame") }.accessibilityLabel("上一帧")
            Button { vm.stepFrames(1) } label: { Image(systemName: "forward.frame") }.accessibilityLabel("下一帧")
            Toggle(isOn:Binding(get:{ vm.project.loop },set:{ vm.setTimelinePreview(vm.project.previewRange,loop:$0) })) {
                Image(systemName: "repeat")
            }
                .toggleStyle(.button).tint(vm.project.loop ? Theme.accent : Theme.secondary)
                .accessibilityLabel("循环预览").accessibilityIdentifier("timeline.loop")
            Button { vm.pause(); production = true } label: {
                Image(systemName:"film.stack").frame(width:32,height:36)
            }.accessibilityLabel("长镜头、分段与精确定位").accessibilityIdentifier("timeline.production")
            Stepper(String(format: "%.1fs", vm.project.duration),
                    value: Binding(get: { vm.project.duration }, set: { v in vm.mutate { $0.duration = max(0.5, (v * 10).rounded() / 10) } }),
                    in: 0.5...max(120,vm.project.duration), step: 0.5)
                .font(.caption)
            Button { vm.addMarkerAtPlayhead() } label: { Image(systemName: "flag") }
                .foregroundStyle(vm.project.markersList.contains { abs($0.time - vm.currentTime) <= 1e-8 } ? Theme.accent : Theme.text)
            if vm.selectedMarker != nil {
                Button(role: .destructive) { vm.deleteSelectedMarker() } label: { Image(systemName: "flag.slash") }
            }
            Menu {
                Section("帧率 · 不拉伸关键帧与声音") {
                    ForEach(FrameClock.presets.sorted { $0.rate < $1.rate }, id:\.self) { clock in
                        rateChoice(clock)
                    }
                    Menu("其他整数帧率") {
                        ForEach(Array(stride(from:1, through:FrameClock.editingRates.upperBound, by:20)), id:\.self) { start in
                            let end = min(start + 19, FrameClock.editingRates.upperBound)
                            Menu("\(start)–\(end) fps") {
                                ForEach(start...end, id:\.self) { n in
                                    let clock = FrameClock(nominal:n)
                                    if !FrameClock.presets.contains(clock) { rateChoice(clock) }
                                }
                            }
                        }
                    }
                }
            } label: {
                Text(vm.project.frameClock.display + " fps").font(.caption.monospacedDigit())
            }
            .accessibilityIdentifier("timeline.rate").fixedSize()
        }
    }

    private func selectKey(_ ref: KeySel, key: Keyframe, forDrag: Bool) {
        vm.pause()
        if adding && !forDrag && vm.selectedKeys.contains(ref) {
            vm.selectedKeys.remove(ref)
            if primary == ref { primary = nil }
        } else {
            if adding { vm.selectedKeys.insert(ref) }
            else if !forDrag || !vm.selectedKeys.contains(ref) { vm.selectedKeys = [ref] }
            primary = ref
        }
        vm.scrub(to: key.time)
    }

    private func selectedKeyBar(_ sel: KeySel, key: Keyframe) -> some View {
        let count = vm.selectedKeys.count
        let current = rowTitle(sel.row)
        return HStack(spacing: 10) {
            Text(count > 1 ? "\(count) 个关键帧" : current.0 + " · " + current.1 + String(format: " %.3fs", key.time))
                .font(.caption.monospacedDigit()).foregroundStyle(Theme.accent)
                .accessibilityIdentifier("timeline.selection")
            if let track = sel.row.track(in: vm.project), !track.isDiscrete {
                Button {
                    vm.pause()
                    let title = rowTitle(sel.row)
                    graph = TimelineGraphDraft(ref: sel, original: key, track: track,
                                               title: title.0 + " · " + title.1, fps: vm.project.fps, frameRate: vm.project.frameRate)
                } label: { Image(systemName: "chart.xyaxis.line") }
                .accessibilityLabel("数值曲线").accessibilityIdentifier("timeline.graph")
                if let motion = key.motion {
                    Menu(motion.label(at:key.time)) {
                        Button("编辑逐键运动…") { openCurves() }
                        ForEach(Easing.allCases,id:\.self) { easing in
                            Button(easing.displayName) { vm.setTimelineEasing(easing) }
                        }
                    }.accessibilityIdentifier("timeline.key.motion")
                } else {
                    Picker("缓动", selection: Binding(get: { key.easing }, set: { vm.setTimelineEasing($0) })) {
                        ForEach(Easing.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }.pickerStyle(.menu).fixedSize()
                }
                modifierMenu(sel)
                if key.easing == .bezier { curveButton(sel, key: key) }
            }
            Button { vm.moveTimelineKeys(by: -1 / max(1,vm.project.frameRate)) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("选帧左移一帧").accessibilityIdentifier("timeline.nudgeBack")
            Button { vm.moveTimelineKeys(by: 1 / max(1,vm.project.frameRate)) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("选帧右移一帧").accessibilityIdentifier("timeline.nudgeForward")
            Button(role: .destructive) { vm.deleteTimelineKeys() } label: { Image(systemName: "trash") }
                .accessibilityLabel("删除选中的关键帧").accessibilityIdentifier("timeline.delete")
            Button { clearSelection() } label: { Image(systemName: "xmark.circle") }
                .accessibilityLabel("清空选择")
        }
    }

    private func modifierMenu(_ sel: KeySel) -> some View {
        Menu {
            Button("无") { editTrack(sel.row) { $0.modifier = nil } }
            Button("往复 (Oscillate)") { editTrack(sel.row) { $0.modifier = .oscillate } }
            Button("弹跳 (Bounce)") { editTrack(sel.row) { $0.modifier = .bounce(decay: 0.5) } }
            Button("随机 (Noise)") { editTrack(sel.row) { $0.modifier = .noise(amplitude: 2, seed: 7) } }
            Button("平滑 (Smooth)") { editTrack(sel.row) { $0.modifier = .smooth } }
        } label: { Image(systemName: "slider.horizontal.3") }
        .accessibilityLabel("当前轨道修饰器")
    }

    private func curveButton(_ sel: KeySel, key: Keyframe) -> some View {
        Button { showCurve = true } label: { Image(systemName: "waveform.path.ecg") }
            .accessibilityLabel("编辑贝塞尔缓动")
            .sheet(isPresented: $showCurve) {
                VStack(spacing: 12) {
                    Text("缓动曲线").font(.headline)
                    CurveEditor(cp1: key.cp1 ?? Vec2(0.42, 0), cp2: key.cp2 ?? Vec2(0.58, 1),
                                others: keys(sel.row).filter { $0.id != key.id && $0.easing == .bezier }.compactMap { k in k.cp1.map { ($0, k.cp2 ?? Vec2(0.58, 1)) } }) { cp1, cp2 in
                        editTrack(sel.row) { track in
                            track.update(id: key.id, easing: .bezier)
                            track.update(id: key.id, cp1: cp1, cp2: cp2)
                        }
                    }
                    Button("完成") { showCurve = false }
                }
                .padding().animuseAppearance().presentationDetents([.height(420)])
            }
    }

    private func keys(_ row: Row) -> [Keyframe] { row.track(in: vm.project)?.keys ?? [] }

    private func editTrack(_ row: Row, _ edit: (inout Track) -> Void) {
        vm.mutate(label: "编辑轨道") { p in row.edit(in: &p, edit) }
    }

    private func rowTitle(_ row: Row) -> (String, String) {
        let p = vm.project
        switch row {
        case .bone(let id, let prop): return (p.bone(id)?.name ?? "骨骼", prop.title)
        case .layer(let id, let prop): return (p.layer(id)?.name ?? "图层", prop.title)
        case .switchLayer(let id): return (p.layer(id)?.name ?? "切换", "换画")
        case .camera(let prop): return ("相机", prop.title)
        }
    }

    private func label(_ row: Row) -> some View {
        let t = rowTitle(row)
        let muted = row.track(in: vm.project)?.isMuted == true
        let labelColor: LayerProduction.Color?
        switch row {
        case .layer(let id, _), .switchLayer(let id): labelColor = vm.project.layer(id)?.production?.color
        default: labelColor = nil
        }
        return Button {
            switch row {
            case .bone(let id, _): vm.selectBone(id)
            case .layer(let id, _), .switchLayer(let id): vm.selectLayer(id)
            case .camera: break
            }
            vm.pause()
            let key = keys(row).min { abs($0.time - vm.currentTime) < abs($1.time - vm.currentTime) }
            if let key { selectKey(KeySel(row: row, keyID: key.id), key: key, forDrag: false) }
        } label: {
            HStack(spacing: 4) {
                if muted {
                    Image(systemName: "pause.circle.fill").font(.caption2).foregroundStyle(Theme.secondary)
                }
                if let labelColor {
                    Circle().fill(labelColor.swatch).frame(width: 6, height: 6).accessibilityHidden(true)
                }
                Text(t.0).font(.caption2).foregroundStyle(Theme.text).lineLimit(1)
                Text(t.1).font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1)
            }.padding(.leading, 8).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        }.buttonStyle(.plain)
        .accessibilityLabel(t.0 + "，" + t.1 + (muted ? "，通道已静音" : ""))
        .accessibilityHint("选择离播放头最近的关键帧")
        .accessibilityIdentifier("timeline.row." + row.id)
        .contextMenu {
            if TimelineEditing.canMute(row,in:vm.project) {
                Button {
                    vm.setTimelineMute(!muted,row:row)
                } label: {
                    Label(muted ? "恢复动画通道" : "静音动画通道",systemImage:muted ? "play.circle" : "pause.circle")
                }.accessibilityIdentifier("timeline.row.mute")
            }
        }
    }

    private func ruler(pps: Double) -> some View {
        Canvas { ctx, size in
            if let area = vm.project.previewTimes {
                let rect = CGRect(x:area.start * pps,y:0,width:max(1,(area.end-area.start) * pps),height:size.height)
                ctx.fill(Path(rect),with:.color(Theme.accent.opacity(0.14)))
                var bar = Path()
                bar.move(to:CGPoint(x:rect.minX,y:1))
                bar.addLine(to:CGPoint(x:rect.maxX,y:1))
                ctx.stroke(bar,with:.color(Theme.accent),lineWidth:2)
            }
            let step = niceStep(pps: pps)
            var t = 0.0
            while t <= vm.project.duration + 1e-9 {
                let x = t * pps
                ctx.draw(Text(String(format: "%.1f", t)).font(.system(size: 9)).foregroundColor(Theme.secondary), at: CGPoint(x: min(max(12, x), max(12, size.width - 16)), y: 6))
                var p = Path()
                p.move(to: CGPoint(x: x, y: 13)); p.addLine(to: CGPoint(x: x, y: 20))
                ctx.stroke(p, with: .color(Theme.secondary.opacity(0.6)), lineWidth: 1)
                t += step
            }
            for m in vm.project.sortedMarkers {
                let x = m.time * pps
                let sel = m.id == vm.selectedMarker
                var pole = Path(); pole.move(to: CGPoint(x: x, y: 2)); pole.addLine(to: CGPoint(x: x, y: 20))
                ctx.stroke(pole, with: .color(Color(hexString: m.colorHex)), lineWidth: sel ? 2 : 1.2)
                var flag = Path(); flag.move(to: CGPoint(x: x, y: 2)); flag.addLine(to: CGPoint(x: x + 9, y: 5)); flag.addLine(to: CGPoint(x: x, y: 8)); flag.closeSubpath()
                ctx.fill(flag, with: .color(Color(hexString: m.colorHex)))
                if pps > 60 { ctx.draw(Text(m.name).font(.system(size: 8)).foregroundColor(Theme.secondary), at: CGPoint(x: x + 2, y: 27)) }
            }
            let px = vm.currentTime * pps
            var ph = Path()
            ph.move(to: CGPoint(x: px, y: 0)); ph.addLine(to: CGPoint(x: px, y: size.height))
            ctx.stroke(ph, with: .color(Theme.playhead), lineWidth: 1.5)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !rulerDragging {
                    rulerDragging = true
                    if let m = vm.project.sortedMarkers.min(by: { abs($0.time * pps - v.location.x) < abs($1.time * pps - v.location.x) }), abs(m.time * pps - v.location.x) <= 8 {
                        vm.selectedMarker = m.id
                        vm.scrub(to: m.time)
                        grabbedFlag = true
                        return
                    }
                }
                if !grabbedFlag { vm.scrub(to: v.location.x / pps) }
            }
            .onEnded { _ in rulerDragging = false; grabbedFlag = false })
    }

    private func niceStep(pps: Double) -> Double {
        for s in [0.1, 0.2, 0.25, 0.5, 1, 2, 5, 10, 20, 30, 60, 120, 300, 600, 1200, 1800] where s * pps >= 44 { return s }
        return max(3600,vm.project.duration / 6)
    }

    private func snapDelta(_ dx: CGFloat, pps: Double) -> Double {
        let fps = max(1,vm.project.frameRate)
        return (Double(dx) * fps / pps).rounded() / fps
    }

    private func hit(_ keys: [Keyframe], x: CGFloat, pps: Double) -> Keyframe? {
        let t = Double(x) / pps
        guard let k = keys.min(by: { abs($0.time - t) < abs($1.time - t) }),
              abs(k.time - t) * pps <= 9 else { return nil }
        return k
    }

    private func editorialColor(_ label: Keyframe.EditorialLabel) -> Color {
        switch label {
        case .red: return Color(red: 0.99, green: 0.40, blue: 0.45)
        case .orange: return Color(red: 1, green: 0.70, blue: 0.37)
        case .green: return Color(red: 0.45, green: 0.87, blue: 0.61)
        case .blue: return Color(red: 0.43, green: 0.70, blue: 1)
        case .violet: return Color(red: 0.75, green: 0.60, blue: 1)
        case .cadetBlue: return Color(red: 0.37, green: 0.62, blue: 0.63)
        case .coral: return Color(red: 1, green: 0.50, blue: 0.31)
        case .pink: return Color(red: 1, green: 0.60, blue: 0.83)
        case .tan: return Color(red: 0.82, green: 0.71, blue: 0.55)
        case .turquoise: return Color(red: 0.25, green: 0.88, blue: 0.82)
        case .yellow: return Color(red: 1, green: 0.90, blue: 0.25)
        }
    }

    private func mergedTrack(_ lanes:[Row], pps:Double) -> some View {
        let items = mergedIndex
        func update() {
            mergedIndex = TimelineEditing.mergedColumns(in:vm.project,rows:lanes)
        }
        func nearest(_ x:CGFloat) -> TimelineEditing.MergedColumn? {
            let time = Double(x)/pps
            guard let column = items.min(by:{ abs($0.time-time) < abs($1.time-time) }),
                  abs(column.time-time)*pps <= 9 else { return nil }
            return column
        }
        return Canvas { context,size in
            context.fill(Path(CGRect(x:0,y:3,width:size.width,height:size.height-6)),with:.color(Theme.card))
            for column in items {
                let selected = !column.keys.isDisjoint(with:vm.selectedKeys)
                var time = column.time
                if let drag, column.keys.contains(drag.ref) || (selected && (adding || vm.selectedKeys.contains(drag.ref))) {
                    time += drag.delta
                }
                let height:CGFloat = column.keys.count > 1 ? 16 : 9
                let rect = CGRect(x:CGFloat(time*pps)-4,y:(size.height-height)/2,width:8,height:height)
                context.fill(Path(roundedRect:rect,cornerRadius:2),with:.color(selected ? Theme.accent : Theme.text))
            }
            context.fill(Path(CGRect(x:CGFloat(vm.currentTime*pps),y:0,width:1,height:size.height)),with:.color(Theme.playhead))
        }
        .contentShape(Rectangle())
        .onAppear { update() }
        .onChange(of:vm.revision) { _,_ in update() }
        .onChange(of:vm.documentEpoch) { _,_ in update() }
        .onChange(of:lanes) { _,_ in update() }
        .accessibilityLabel("合并通道，共\(items.count)列，长标记代表多个键")
        .accessibilityIdentifier("timeline.merged")
        .gesture(DragGesture(minimumDistance:0)
            .updating($drag) { value,state,_ in
                guard abs(value.translation.width) >= 3, let ref = nearest(value.startLocation.x)?.keys.first else { return }
                state = DragPreview(ref:ref,delta:snapDelta(value.translation.width,pps:pps))
            }
            .onEnded { value in
                vm.pause()
                guard let column = nearest(value.startLocation.x) else {
                    if !adding { clearSelection() }
                    vm.scrub(to:Double(value.location.x)/pps)
                    return
                }
                let moving = abs(value.translation.width) >= 3
                if adding && !moving && column.keys.isSubset(of:vm.selectedKeys) {
                    vm.selectedKeys.subtract(column.keys)
                } else if adding || (moving && column.keys.isSubset(of:vm.selectedKeys)) {
                    vm.selectedKeys.formUnion(column.keys)
                } else { vm.selectedKeys = column.keys }
                primary = vm.selectedKeys.first
                vm.scrub(to:column.time)
                if moving { vm.moveTimelineKeys(by:snapDelta(value.translation.width,pps:pps)) }
            })
    }

    private func track(_ row: Row, pps: Double) -> some View {
        let ks = keys(row)
        let muted = row.track(in: vm.project)?.isMuted == true
        return Canvas { ctx, size in
            ctx.fill(Path(CGRect(x: 0, y: 3, width: size.width, height: size.height - 6)), with: .color(Theme.card))
            for k in ks {
                let ref = KeySel(row: row, keyID: k.id)
                let sel = vm.selectedKeys.contains(ref)
                var t = k.time
                if let drag, drag.ref == ref || (sel && (adding || vm.selectedKeys.contains(drag.ref))) {
                    t += drag.delta
                }
                let x = CGFloat(t * pps)
                let rect = CGRect(x: x - 4, y: size.height / 2 - 4, width: 8, height: 8)
                let ink = k.editorialLabel.map(editorialColor) ?? Theme.text
                let tile = Path(roundedRect: rect, cornerRadius: 2)
                ctx.fill(tile, with: .color(ink.opacity(muted ? 0.42 : 1)))
                if sel {
                    ctx.stroke(Path(roundedRect: rect.insetBy(dx: -1.5, dy: -1.5), cornerRadius: 3),
                               with: .color(Theme.accent), lineWidth: 1.5)
                }
            }
            let px = vm.currentTime * pps
            var ph = Path()
            ph.move(to: CGPoint(x: px, y: 0)); ph.addLine(to: CGPoint(x: px, y: size.height))
            ctx.stroke(ph, with: .color(Theme.playhead.opacity(0.9)), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($drag) { v, state, _ in
                if let key = hit(ks, x: v.startLocation.x, pps: pps), abs(v.translation.width) >= 3 {
                    state = DragPreview(ref: KeySel(row: row, keyID: key.id), delta: snapDelta(v.translation.width, pps: pps))
                }
            }
            .onChanged { v in
                if hit(ks, x: v.startLocation.x, pps: pps) == nil {
                    if vm.isPlaying { vm.pause() }
                    vm.scrub(to: Double(v.location.x) / pps)
                }
            }
            .onEnded { v in
                guard let k = hit(ks, x: v.startLocation.x, pps: pps) else {
                    if !adding { clearSelection() }
                    return
                }
                let dragging = abs(v.translation.width) >= 3
                selectKey(KeySel(row: row, keyID: k.id), key: k, forDrag: dragging)
                if dragging { vm.moveTimelineKeys(by: snapDelta(v.translation.width, pps: pps)) }
            })
    }
}

struct WaveformStrip: View {
    var wave: [Float]
    var playhead: Double
    var body: some View {
        Canvas { ctx, size in
            let n = wave.count
            guard n > 0 else { return }
            let barW = size.width / CGFloat(n)
            ctx.fill(Path(CGRect(x: 0, y: 3, width: size.width, height: size.height - 6)), with: .color(Theme.card))
            for (i, v) in wave.enumerated() {
                let h = max(1.5, CGFloat(v) * (size.height - 8))
                let x = CGFloat(i) * barW + barW * 0.15
                ctx.fill(Path(CGRect(x: x, y: (size.height - h) / 2, width: max(1, barW * 0.7), height: h)), with: .color(Theme.green.opacity(0.85)))
            }
            let px = CGFloat(max(0, min(1, playhead))) * size.width
            ctx.fill(Path(CGRect(x: px, y: 0, width: 1.5, height: size.height)), with: .color(Theme.playhead.opacity(0.9)))
        }
    }
}


/// A non-destructive timeline lens: spans are bars and keys are ticks, never
/// interpolation of audio, comments or drawings as scalar animation values.
private struct TimelineFinderPanel: View {
    typealias F = TimelineFinder
    @EnvironmentObject private var vm:AppModel
    let session:F.Window
    @State private var text:String
    @State private var family:F.Family
    @State private var result:F.Result?
    @State private var version:Int?
    @State private var focusedID:String?
    @State private var focusedEvent:Int?
    @FocusState private var editing:Bool

    init(session:F.Window) {
        self.session = session
        _text = State(initialValue:session.query.text)
        _family = State(initialValue:session.query.family)
    }

    private func refresh() {
        guard session.id == vm.currentTrackBrowser?.id else { return }
        result = F.search(in:vm.project,query:session.query)
        if version == nil, let ordinal = session.row {
            focusedID = result?.row(ordinal)?.id
            focusedEvent = session.event
        } else { focusedID = nil; focusedEvent = nil }
        version = vm.revision
    }

    private func apply(_ page:Int = 1) {
        let query = F.Query(family:family,text:text.trimmingCharacters(in:.whitespacesAndNewlines))
        guard query.valid else { vm.showToast("请缩短关键词并移除控制字符（最多 128 字节）",error:true); return }
        editing = false
        vm.showTrackBrowser(query,page:page)
    }

    var body: some View {
        VStack(spacing:2) {
            HStack(spacing:6) {
                Picker("轨类",selection:$family) {
                    ForEach(F.Family.allCases) { kind in Text(kind.rawValue).tag(kind) }
                }.labelsHidden().pickerStyle(.menu).accessibilityIdentifier("timeline.finder.family")
                    .onChange(of:family) { _,_ in apply() }
                TextField("名称、通道、颜色",text:$text)
                    .textFieldStyle(.roundedBorder).focused($editing)
                    .submitLabel(.search).onSubmit { apply() }
                    .accessibilityIdentifier("timeline.finder.query")
                Button { apply() } label: {
                    Image(systemName:"magnifyingglass").frame(width:34,height:36)
                }.accessibilityLabel("检索").accessibilityIdentifier("timeline.finder.run")
                Button("关闭") { vm.trackBrowser = nil }
                    .accessibilityIdentifier("timeline.finder.close")
            }.padding(.horizontal,8)
            if let result, version == vm.revision {
                content(result)
            } else { ProgressView() }
        }
        .onAppear { refresh() }
        .onChange(of:vm.revision) { _,_ in refresh() }
    }

    @ViewBuilder private func content(_ result:F.Result) -> some View {
        let page = min(session.page,result.pages)
        HStack(spacing:8) {
            Text("\(result.rows.count) 轨 · \(page)/\(result.pages) 页").lineLimit(1)
            Spacer()
            Text(vm.frameLabel).monospacedDigit()
            Button { vm.showTrackBrowser(result.query,page:page-1) } label: {
                Image(systemName:"chevron.left").frame(width:30,height:28)
            }.accessibilityLabel("上一页").disabled(page <= 1)
            Button { vm.showTrackBrowser(result.query,page:page+1) } label: {
                Image(systemName:"chevron.right").frame(width:30,height:28)
            }.accessibilityLabel("下一页").disabled(page >= result.pages)
        }.font(.caption).padding(.horizontal,10)
        if result.rows.isEmpty {
            Text("没有匹配的轨道。试试「全部」或减少关键词。").font(.caption).padding()
            Spacer()
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:3) {
                        ForEach(Array(result.indices(page)),id:\.self) { index in
                            rowView(result.rows[index],ordinal:index+1).id(index+1)
                            Divider()
                        }
                    }.padding(.horizontal,10)
                }
                .onAppear {
                    if let target = session.row { proxy.scrollTo(target,anchor:.center) }
                }
            }
        }
    }

    private func rowView(_ row:F.Row,ordinal:Int) -> some View {
        let hit = row.nearest(vm.currentTime,keeping:row.id == focusedID ? focusedEvent : nil)
        let event = row.events[hit-1]
        let active = abs(event.start-vm.currentTime) < 1e-9
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:4) {
                Text("\(ordinal) · \(row.title)").font(.caption.bold()).lineLimit(1)
                Spacer()
                Text("\(hit)/\(row.events.count)").font(.caption.monospacedDigit())
                jumpButton(row,number:hit-1,symbol:"chevron.left",name:"上一处")
                    .accessibilityIdentifier("timeline.finder.jump.\(ordinal).previous")
                jumpButton(row,number:hit,symbol:"scope",name:"定位")
                    .accessibilityIdentifier("timeline.finder.jump.\(ordinal).current")
                jumpButton(row,number:hit+1,symbol:"chevron.right",name:"下一处")
                    .accessibilityIdentifier("timeline.finder.jump.\(ordinal).next")
            }
            strip(row)
            Text("\(event.position(in:vm.project)) · \(event.detail)")
                .font(.caption2.monospacedDigit()).foregroundStyle(active ? Theme.accent : Theme.secondary)
                .lineLimit(1).padding(.bottom,3)
        }
        .accessibilityElement(children:.contain)
        .accessibilityIdentifier("timeline.finder.row.\(ordinal)")
    }

    private func jumpButton(_ row:F.Row,number:Int,symbol:String,name:String) -> some View {
        Button {
            jump(row,number:number)
        } label: { Image(systemName:symbol).frame(width:32,height:32) }
        .disabled(row.event(number) == nil)
        .accessibilityLabel("\(row.title) · \(name)")
    }

    private func jump(_ row:F.Row,number:Int) {
        guard let event = row.event(number) else { return }
        guard session.id == vm.currentTrackBrowser?.id, version == vm.revision else { refresh(); return }
        editing = false
        focusedID = row.id; focusedEvent = number
        vm.pause()
        vm.scrub(to:event.start)
    }

    private func strip(_ row:F.Row) -> some View {
        let duration = max(0.0001,vm.project.duration)
        let cursor = vm.currentTime
        return GeometryReader { geometry in
            Canvas { canvas,size in
                let scale = size.width / CGFloat(duration)
                let ink = row.muted ? Theme.secondary : Theme.accent
                for event in row.events {
                    let x = min(size.width-2,CGFloat(event.start)*scale)
                    let width = max(2,min(size.width-x,CGFloat((event.end ?? event.start)-event.start)*scale))
                    if event.end != nil {
                        canvas.fill(Path(CGRect(x:x,y:5,width:width,height:10)),with:.color(ink.opacity(0.4)))
                    }
                    canvas.fill(Path(CGRect(x:x,y:3,width:2,height:14)),with:.color(ink))
                }
                canvas.fill(Path(CGRect(x:min(size.width-1,CGFloat(cursor)*scale),y:0,width:1,height:20)),with:.color(Theme.text))
            }
            .frame(height:20).background(Theme.secondary.opacity(0.09)).clipShape(RoundedRectangle(cornerRadius:4))
            .contentShape(Rectangle())
            .onTapGesture { location in
                let t = duration*Double(location.x/max(1,geometry.size.width))
                jump(row,number:row.nearest(t))
            }
        }.frame(height:20)
    }
}

/// Keep the transport uncluttered. The selected count is a ceiling, not a
/// promise that the GPU can keep that many full-resolution frames.
private struct PreviewFrameSettings: View {
    @EnvironmentObject var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var proposed = 100

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(vm.renderer?.previewFrames.report(onion:vm.onionSkin) ?? "没有可用的 Metal 画布。")
                        .font(.callout.monospacedDigit())
                        .accessibilityIdentifier("timeline.previewCache.status")
                    if let frames = vm.renderer?.previewFrames {
                        Stepper("上限 \(proposed) 帧", value:$proposed, in:1...300)
                            .accessibilityIdentifier("timeline.previewCache.step")
                        Picker("常用帧数", selection:$proposed) {
                            ForEach(Array(Set([12, 24, 48, 100, 300, proposed])).sorted(), id:\.self) { count in
                                Text("\(count)").tag(count)
                            }
                        }
                        Button(frames.limit == 0 ? "开启缓存" : "应用新上限并清空") {
                            vm.applyPreviewCache(.limit(proposed))
                        }.disabled(proposed == frames.limit)
                            .accessibilityIdentifier("timeline.previewCache.apply")
                        Button("清空已存帧") { vm.applyPreviewCache(.clear) }
                            .disabled(frames.limit == 0)
                            .accessibilityIdentifier("timeline.previewCache.clear")
                        Button("关闭并清空") { vm.applyPreviewCache(.limit(0)) }
                            .disabled(frames.limit == 0)
                            .accessibilityIdentifier("timeline.previewCache.off")
                    }
                } header: { Text("本窗口 · 仅播放时使用") } footer: {
                    Text("开启后，播放画面按工程帧率取样。声音、暂停定位与导出不变。越大的画面可保留的帧数越少；画面或视图变化会重新缓存，内存紧张时自动关闭。")
                }
            }
            .navigationTitle("预览帧缓存")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } }
        }
        .onAppear {
            if let limit = vm.renderer?.previewFrames.limit, limit > 0 { proposed = limit }
        }
    }
}
