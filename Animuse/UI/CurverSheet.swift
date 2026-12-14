import SwiftUI
import UIKit

struct CurverButton: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    @State private var open = false
    var body: some View {
        Button { vm.pause(); open = true } label: {
            Label(layer.curvers != nil ? "编辑曲线变形…" : "曲线变形与压缩…", systemImage:"point.topleft.down.to.point.bottomright.curvepath")
        }
        .font(.caption)
        .buttonStyle(.bordered)
        .accessibilityIdentifier("curver.open")
        .sheet(isPresented:$open) { CurverSheet(layerID:layer.id).environmentObject(vm) }
    }
}

private struct CurverSheet: View {
    struct Draft: Equatable {
        var start = Vec2.zero
        var end = Vec2(100,0)
        var points = [Vec2.zero, Vec2(50,0), Vec2(100,0)]
        var widths = [1.0,1,1]
        var bones: [UUID?] = [nil,nil,nil]
        var compress = true
        var radius = 0.0
        var hold = false
        var easing: Easing = .easeInOut
        var rest: [Vec2]?
        var restPath: [Vec2]? {
            guard var result = rest, result.count == points.count else { return nil }
            result[0] = start; result[result.count-1] = end
            return result
        }
        mutating func moveAxis(_ i:Int, to p:Vec2) {
            if i == 0 { start = p }
            else if rest == nil || i == points.count-1 { end = p }
            else if rest?.indices.contains(i) == true { rest?[i] = p }
        }
        mutating func reset(_ count:Int) {
            rest = nil
            let a = start, b = end
            points = (0..<count).map { a.lerp(b,Double($0)/Double(count-1)) }
            widths = Array(repeating:1, count:count)
            bones = Array(repeating:nil, count:count)
        }
        var track: CurverTrack {
            let key = CurverKey(time:0,controls:points,widths:widths,easing:easing,hold:hold)
            return CurverTrack(start:start,end:end,compress:compress,radius:radius,bones:bones,keys:[key],restPath:restPath)
        }
    }
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID
    @State private var index = 0
    @State private var selected = 1
    @State private var draft = Draft()
    @State private var loaded = Draft()
    @State private var epoch: UUID?
    @State private var revision = 0
    @State private var status = ""
    @State private var drag: Int?
    @State private var remove = false
    @State private var discard = false
    @State private var zoom = 0.68
    @State private var axis = false
    @State private var dialing = false
    @State private var writingAxis = false
    @State private var eraseGroup = false
    @State private var eraseSharedKey = false

    private var tracks: [CurverTrack] { vm.project.layer(layerID)?.curvers ?? [] }
    private var track: CurverTrack? { tracks.indices.contains(index) ? tracks[index] : nil }
    private var changed: Bool { draft != loaded }
    private var hasKey: Bool { track?.keys.contains(where:{ abs($0.time-vm.currentTime) < 1e-7 }) == true }

    var body: some View {
        NavigationStack {
            Form {
                if let layer = vm.project.layer(layerID) {
                    Section {
                        navigation
                        editor(layer)
                        transport
                        if changed {
                            Button("放弃本次修改") { draft = loaded; selected = 0 }
                        }
                        if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
                    } footer: {
                        Text("拖动蓝点改变曲线，橙点表示选中项。先写入，再切换帧。预览为图层局部空间，不含相机和后期特效。")
                    }
                    parameters(layer)
                    if let active = track {
                        sharing(active)
                        if (active.keys.first?.controls.count ?? 0) >= 3 {
                            Section {
                                Button("编辑原轴动画 · \(active.axisKeys?.count ?? 0) 帧") {
                                    if valid() { writingAxis = true }
                                }
                                    .disabled(changed).accessibilityIdentifier("curver.source")
                                if let keys = active.axisKeys {
                                    ScrollView(.horizontal,showsIndicators:false) {
                                        LazyHStack {
                                            ForEach(keys,id:\.time) { key in
                                                Button(String(format:"原轴 %.3fs",key.time)) { jump(key.time) }
                                                    .buttonStyle(.bordered)
                                            }
                                        }
                                    }.disabled(changed)
                                }
                            } footer: {
                                Text("在当前时刻单独调整原点与切线倍率，不替换变形控制点和宽度键。在共享组内同步。")
                            }
                        }
                        Section {
                            Button("智能曲线拨杆 · \(active.dials?.count ?? 0) 根驱动骨") { dialing = true }
                                .disabled(changed || vm.project.bones.isEmpty)
                                .accessibilityIdentifier("curver.dial")
                        } footer: {
                            Text("先在工程中创建驱动骨。拨杆按骨骼角度叠加控制点偏移和宽度，不替换时间键。")
                        }
                        Section {
                            Button(active.sharedID == nil ? "删除当前变形帧" : "删除共享变形帧…",role:.destructive) {
                                if active.sharedID != nil { eraseSharedKey = true }
                                else { erase(onlyKey:true) }
                            }
                                .disabled(!hasKey || changed || (active.sharedID != nil && active.keys.count == 1))
                                .accessibilityIdentifier("curver.removeKey")
                            Button("仅从本层移除此曲线…",role:.destructive) { remove = true }
                                .disabled(changed)
                                .accessibilityIdentifier("curver.remove")
                        }
                    }
                } else { Text("原图层已移除。") }
            }
            .navigationTitle("曲线变形")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("关闭") { if changed { discard = true } else { dismiss() } }
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button(hasKey ? "更新此帧" : "写入此帧") { commit() }
                        .accessibilityIdentifier("curver.apply")
                }
            }
        }
        .sheet(isPresented:$writingAxis,onDismiss:{ load(index) }) {
            if let track {
                CurverSourceEditor(layerID:layerID,index:index,track:track).environmentObject(vm)
            }
        }
        .sheet(isPresented:$dialing,onDismiss:{ load(index) }) {
            if let track {
                CurverDialEditor(layerID:layerID,index:index,track:track).environmentObject(vm)
            }
        }
        .interactiveDismissDisabled(changed)
        .onAppear { load(0) }
        .confirmationDialog("删除共享组所有图层上的该曲线和全部帧？",isPresented:$eraseGroup) {
            Button("删除整组曲线",role:.destructive) { release(wholeGroup:true) }
        }
        .confirmationDialog("从共享组所有图层删除这个变形帧？",isPresented:$eraseSharedKey) {
            Button("删除共享帧",role:.destructive) { erase(onlyKey:true) }
        }
        .confirmationDialog("仅从本层移除此曲线及其所有帧？",isPresented:$remove) {
            Button("移除曲线",role:.destructive) { erase(onlyKey:false) }
        }
        .confirmationDialog("放弃未写入的修改？",isPresented:$discard) {
            Button("放弃并关闭",role:.destructive) { dismiss() }
        }
    }

    @ViewBuilder private func sharing(_ active:CurverTrack) -> some View {
        let members = active.sharedID.map { vm.project.sharedCurverSlots($0) } ?? []
        let existing = Set(members.map { vm.project.layers[$0.layer].id })
        let available = vm.project.layers.filter { candidate in
            candidate.id != layerID && !existing.contains(candidate.id) &&
            (candidate.kind == .vector || candidate.kind == .image) &&
            candidate.jointPatch == nil && (candidate.curvers?.count ?? 0) < CurverTrack.capacity &&
            !vm.project.linkedSceneList.contains(where: { $0.layers.values.contains(candidate.id) })
        }
        Section {
            if !members.isEmpty {
                Text(members.map { vm.project.layers[$0.layer].name + " · 曲线 " + String($0.curve + 1) }.joined(separator:"、"))
                    .font(.caption).accessibilityIdentifier("curver.members")
            }
            Menu {
                ForEach(available) { other in
                    Button(other.name + " · 追加为曲线 " + String((other.curvers?.count ?? 0)+1)) {
                        guard valid() else { return }
                        do {
                            try vm.shareCurver(layerID:layerID,index:index,with:other.id)
                            load(index); status = "已与「" + other.name + "」共享曲线。"
                        } catch { status = error.localizedDescription }
                    }
                }
            } label: {
                Label("共享到另一画稿层",systemImage:"link")
            }.disabled(changed || available.isEmpty || members.count >= CurverTrack.maxSharedLayers)
                .accessibilityIdentifier("curver.share")
            if !members.isEmpty {
                Button("解除本层共享，保留动画") { release(wholeGroup:false) }
                    .disabled(changed).accessibilityIdentifier("curver.local")
                Button("删除整组曲线…",role:.destructive) { eraseGroup = true }
                    .disabled(changed).accessibilityIdentifier("curver.removeGroup")
            }
        } header: { Text(members.isEmpty ? "共享曲线" : "共享曲线 · \(members.count) 层") }
        footer: {
            Text("在画稿的局部坐标中共用静轴、控制点、时间键和拨杆，任一层编辑会同步到整组。各层位移和其他曲线独立。移除本层曲线不会删除其他层上的曲线。")
        }
    }

    private func release(wholeGroup:Bool) {
        guard valid() else { return }
        do {
            try vm.releaseCurver(layerID:layerID,index:index,eraseGroup:wholeGroup)
            load(min(index,max(0,tracks.count-1)))
            status = wholeGroup ? "已删除整组曲线。" : "本层已独立，保留全部曲线帧。"
        } catch { status = error.localizedDescription }
    }

    private var navigation: some View {
        HStack {
            Menu {
                ForEach(tracks.indices,id:\.self) { i in
                    Button("曲线 \(i+1) · \(tracks[i].keys.count) 帧") { load(i) }
                }
                if tracks.count < CurverTrack.capacity { Button("新建曲线") { load(tracks.count) } }
            } label: {
                Label(track == nil ? "新曲线 \(index+1)" : "曲线 \(index+1)",systemImage:"point.3.connected.trianglepath.dotted")
            }.disabled(changed)
            Spacer()
            Text(vm.frameLabel).monospacedDigit()
        }
        .font(.subheadline)
    }

    @ViewBuilder private var transport: some View {
        HStack {
            Button { jump(vm.currentTime-1/max(1,vm.project.frameRate)) } label: { Image(systemName:"backward.frame") }
                .accessibilityLabel("上一帧")
            Slider(value:Binding(get:{vm.currentTime},set:{ s in
                let fps = max(1,vm.project.frameRate); jump((s*fps).rounded()/fps)
            }), in:0...max(0.001,vm.project.duration)).accessibilityLabel("时间").accessibilityIdentifier("curver.time")
            Button { jump(vm.currentTime+1/max(1,vm.project.frameRate)) } label: { Image(systemName:"forward.frame") }
                .accessibilityLabel("下一帧")
        }.buttonStyle(.plain).disabled(changed)
        if let track {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(track.keys,id:\.time) { key in
                        Button(String(format:"%.3fs",key.time)) { jump(key.time) }
                            .buttonStyle(.bordered)
                            .tint(abs(vm.currentTime-key.time) < 1e-7 ? .orange : .blue)
                    }
                }
            }.disabled(changed).font(.caption.monospacedDigit())
        }
    }

    @ViewBuilder private func parameters(_ layer: Layer) -> some View {
        Section("控制点和宽度") {
            if track == nil {
                Stepper("控制点数 \(draft.points.count)",value:Binding(get:{draft.points.count},set:{ n in
                    draft.reset(n); selected = min(selected,n-1)
                }),in:2...16)
            }
            Picker("选中控制点",selection:$selected) {
                ForEach(draft.points.indices,id:\.self) { i in Text("第 \(i+1) 点").tag(i) }
            }
            if draft.points.indices.contains(selected) {
                pair("位置",item:pointBinding)
                let scale = Binding<Double>(get:{ draft.widths.indices.contains(selected) ? draft.widths[selected] : 1 },
                                            set:{ if draft.widths.indices.contains(selected) { draft.widths[selected] = $0 } })
                HStack {
                    Text("宽度")
                    Slider(value:scale,in:0.05...8)
                        .accessibilityIdentifier("curver.width")
                    Text(String(format:"%.2f×",scale.wrappedValue)).font(.caption.monospacedDigit())
                }
                Picker("绑定骨骼", selection:Binding<UUID?>(get:{
                    draft.bones.indices.contains(selected) ? draft.bones[selected] : nil
                },set:{ bone in
                    if draft.bones.indices.contains(selected) { draft.bones[selected] = bone }
                })) {
                    Text("无").tag(nil as UUID?)
                    ForEach(vm.project.bones) { b in Text(b.name).tag(Optional(b.id)) }
                }
            }
            Toggle("保持至下一帧",isOn:$draft.hold)
            if !draft.hold {
                Picker("出帧缓动",selection:$draft.easing) {
                    ForEach(Easing.allCases.filter({ $0 != .bezier }),id:\.self) { curve in
                        Text(curve.displayName).tag(curve)
                    }
                }
            }
        }
        Section {
            Toggle("按弧长压缩或拉伸",isOn:$draft.compress).accessibilityIdentifier("curver.compress")
            Toggle("编辑绑定轴",isOn:$axis).disabled(track?.axisKeys != nil)
            if axis {
                pair("轴起",item:$draft.start)
                pair("轴终",item:$draft.end)
                if draft.points.count >= 3 {
                    Toggle("弧形静轴",isOn:Binding(get:{ draft.rest != nil },set:{ enabled in
                        draft.rest = enabled ? draft.points : nil
                    })).accessibilityIdentifier("curver.rest")
                    if draft.rest != nil {
                        Button("用当前未蒙皮的控制点作静轴") {
                            draft.rest = draft.points
                            draft.start = draft.points[0]
                            draft.end = draft.points[draft.points.count-1]
                        }
                        if selected > 0 && selected < draft.points.count-1 {
                            pair("静轴点",item:Binding(get:{ draft.points.indices.contains(selected) ? (draft.restPath?[selected] ?? .zero) : .zero },
                                                   set:{ draft.moveAxis(selected,to:$0) }))
                        }
                        Text("拖动橙点可将虚线贴合原本弯曲的画稿。静轴不可折返重叠或交叉，修改会影响全轨。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if track == nil {
                HStack {
                    Button("沿水平轴") { orient(layer,horizontal:true) }
                    Button("沿垂直轴") { orient(layer,horizontal:false) }
                }.buttonStyle(.bordered)
            }
            HStack {
                Text("作用半径")
                TextField("全层",value:$draft.radius,format:.number)
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            }
            HStack {
                Text("预览缩放"); Slider(value:$zoom,in:0.15...1.5)
            }
        } header: { Text("全轨设置") } footer: {
            Text("半径 0 作用于全层，否则按距绑定轴的距离渐隐。关闭压缩时保留原长，超出曲线的部分沿端点切线延伸。绑定轴、骨骼、半径和压缩方式影响整条轨道。")
        }
    }

    private var pointBinding: Binding<Vec2> {
        Binding(get:{ draft.points.indices.contains(selected) ? draft.points[selected] : .zero },
                set:{ if draft.points.indices.contains(selected) { draft.points[selected] = $0 } })
    }
    private func pair(_ label: String, item: Binding<Vec2>) -> some View {
        HStack {
            Text(label)
            TextField("X",value:item.x,format:.number).accessibilityLabel(label+" X")
            TextField("Y",value:item.y,format:.number).accessibilityLabel(label+" Y")
        }.textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation).monospacedDigit()
    }

    private func orient(_ layer: Layer, horizontal: Bool) {
        let b = layer.bounds
        draft.start = horizontal ? Vec2(b.minX,b.center.y) : Vec2(b.center.x,b.minY)
        draft.end = horizontal ? Vec2(b.maxX,b.center.y) : Vec2(b.center.x,b.maxY)
        draft.reset(draft.points.count)
    }
    private func jump(_ time: Double) {
        vm.pause(); vm.scrub(to:time); load(index)
    }
    private func load(_ i:Int) {
        guard let layer = vm.project.layer(layerID) else { return }
        revision = vm.revision; epoch = vm.documentEpoch; status = ""; axis = false; drag = nil
        index = max(0,min(CurverTrack.capacity-1,min(i,tracks.count)))
        if let track, let k = track.sample(at:vm.currentTime) {
            let bones: [UUID?] = track.bones.isEmpty ? Array(repeating:nil,count:k.controls.count) : track.bones
            draft = Draft(start:track.start,end:track.end,points:k.controls,widths:k.widths,bones:bones,
                          compress:track.compress,radius:track.radius,hold:k.hold,easing:k.easing,rest:track.restPath)
        } else {
            draft = Draft()
            orient(layer,horizontal:layer.bounds.width >= layer.bounds.height)
        }
        loaded = draft; selected = min(selected,draft.points.count-1)
    }
    private func valid() -> Bool {
        guard vm.revision == revision && vm.documentEpoch == epoch else {
            load(index); status = "工程已更改，请重新调整。"; return false
        }
        return true
    }
    private func erase(onlyKey:Bool) {
        guard valid() else { return }
        do {
            try vm.removeCurver(layerID:layerID,index:index,time:onlyKey ? vm.currentTime : nil)
            load(min(index,max(0,tracks.count-1)))
        } catch { status = error.localizedDescription }
    }
    private func commit() {
        guard valid() else { return }
        do {
            try vm.setCurver(layerID:layerID,index:index,start:draft.start,end:draft.end,controls:draft.points,
                              widths:draft.widths,compress:draft.compress,time:vm.currentTime,easing:draft.easing,
                              hold:draft.hold,bones:draft.bones,radius:draft.radius,
                              restPath:draft.restPath,straightRest:draft.restPath == nil)
            load(index); status = "变形帧已写入，可以移动时间尺。"
        } catch { status = error.localizedDescription }
    }

    private func editor(_ layer:Layer) -> some View {
        let pose = vm.pose
        let b = layer.bounds
        var active = draft.track
        active.dials = track?.dials
        active.axisKeys = track?.axisKeys
        var list = tracks
        if list.indices.contains(index) { list[index] = active } else { list.append(active) }
        var preview = layer
        preview.curvers = list
        let spline = CurverSpline(active,pose:pose)
        let curve = spline?.path ?? []
        let axisHandles = draft.restPath ?? [draft.start,draft.end]
        let axisLine = spline?.bindPath ?? axisHandles
        let driven = active.resolved(active.keys[0],rotations:pose.dialRotations).controls
        let bias = driven.indices.map { driven[$0]-draft.points[$0] }
        let handles = axis ? axisHandles : driven.indices.map { i in
            draft.bones[i].map { pose.skinMatrix(forBone:$0).apply(driven[i]) } ?? driven[i]
        }
        let art = VectorPointPose(layer:preview,pose:pose).flatMap { try? $0.renderedArt(layer:preview,pose:pose) }
        let grid = layer.kind == .image ? try? CurverImageGrid(layer:preview,pose:pose) : nil
        let png = grid == nil ? nil : vm.project.assets.first(where: { $0.id == layer.assetID }).flatMap { VectorRasterizer.image(fromBase64:$0.pngBase64) }
        return GeometryReader { region in
            let k = zoom * min(region.size.width / max(1,b.width),region.size.height / max(1,b.height))
            let shift = Vec2(region.size.width/2,region.size.height/2)-b.center*k
            let point: (Vec2)->CGPoint = { p in CGPoint(x:p.x*k+shift.x,y:p.y*k+shift.y) }
            Canvas { context, _ in
                context.withCGContext { cg in
                    cg.saveGState()
                    cg.translateBy(x:shift.x,y:shift.y); cg.scaleBy(x:k,y:k)
                    if let art {
                        for shape in art.shapes { VectorRasterizer.draw(shape,in:cg) }
                    }
                    if let grid, let png { grid.drawPreview(png,in:cg) }
                    cg.restoreGState()
                }
                let line = Path { path in
                    path.move(to:point(axisLine[0]))
                    for q in axisLine.dropFirst() { path.addLine(to:point(q)) }
                }
                context.stroke(line, with:.color(.white.opacity(0.6)), style:StrokeStyle(lineWidth:1,dash:[4,4]))
                if let p = curve.first {
                    var path = Path(); path.move(to:point(p))
                    for q in curve.dropFirst() { path.addLine(to:point(q)) }
                    context.stroke(path,with:.color(.cyan),lineWidth:1.5)
                }
                for i in handles.indices {
                    let p = point(handles[i])
                    let circle = Path(ellipseIn:CGRect(x:p.x-6,y:p.y-6,width:12,height:12))
                    context.fill(circle,with:.color(axis || i==selected ? .orange : .blue))
                    context.stroke(circle,with:.color(.white),lineWidth:1.5)
                }
            }
            .background(Color(white:0.10),in:RoundedRectangle(cornerRadius:12))
            .clipShape(RoundedRectangle(cornerRadius:12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { event in
                guard k > 0 else { return }
                let start = (Vec2(event.startLocation.x,event.startLocation.y)-shift)/k
                let p = (Vec2(event.location.x,event.location.y)-shift)/k
                guard let i = drag ?? handles.indices.min(by:{ handles[$0].distance(to:start) < handles[$1].distance(to:start) }),
                      handles.indices.contains(i), drag != nil || handles[i].distance(to:start)*k <= 26 else { return }
                drag = i
                if axis {
                    draft.moveAxis(i,to:p)
                    if draft.rest != nil { selected = i }
                } else {
                    selected = i
                    let m = draft.bones[i].map { pose.skinMatrix(forBone:$0) } ?? .identity
                    if abs(m.a*m.d-m.b*m.c) > 1e-7 { draft.points[i] = m.inverted.apply(p) - bias[i] }
                }
            }.onEnded { _ in drag = nil })
        }.frame(height:220).accessibilityLabel("曲线控制点预览").accessibilityIdentifier("curver.canvas")
    }

}

extension CurverImageGrid {
    func drawPreview(_ image:CGImage,in cg:CGContext) {
        let grid = self
        cg.saveGState(); cg.setShouldAntialias(false)
        for (i,m) in grid.transforms().enumerated() {
            cg.saveGState()
            cg.concatenate(CGAffineTransform(a:m.a,b:m.b,c:m.c,d:m.d,tx:m.tx,ty:m.ty))
            cg.beginPath()
            for j in 0..<3 {
                let p = grid.source[Int(grid.indices[i*3+j])]
                let point = CGPoint(x:p.x,y:p.y)
                if j==0 { cg.move(to:point) } else { cg.addLine(to:point) }
            }
            cg.closePath(); cg.clip()
            cg.translateBy(x:0,y:grid.bounds.minY + grid.bounds.maxY); cg.scaleBy(x:1,y:-1)
            cg.draw(image,in:grid.bounds.cgRect)
            cg.restoreGState()
        }
        cg.restoreGState()
    }
}

/// The chooser and the actual key editor are intentionally separate: opening
/// a stop loads all its raw offsets instead of overwriting the other points.
private struct CurverDialEditor: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID
    let index: Int
    let track: CurverTrack
    @State private var driver: UUID?
    @State private var angle = 45.0
    @State private var stop: CurverDialStop?
    @State private var selected = 0
    @State private var revision = 0
    @State private var epoch: UUID?
    @State private var status = ""
    @State private var confirmDelete = false
    @State private var discard = false

    private var previous: CurverDialStop? {
        track.dials?.first(where:{$0.driver == driver})?.stops.first(where:{abs($0.angle-angle) <= 1e-7})
    }
    private var count: Int { track.keys.first?.controls.count ?? 0 }
    private var choices: [Bone] {
        vm.project.bones.filter { b in
            !b.tags.contains("local-rig:anchor") && !vm.project.linkedSceneList.contains { $0.bones.values.contains(b.id) }
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("驱动骨",selection:$driver) {
                        Text("请选择").tag(nil as UUID?)
                        ForEach(choices) { bone in Text(bone.name).tag(Optional(bone.id)) }
                    }.disabled(stop != nil)
                    HStack {
                        Text("驱动角度 (°)")
                        TextField("角度",value:$angle,format:.number).keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing).disabled(stop != nil)
                    }
                    if stop == nil {
                        Button(previous == nil ? "新建此角度" : "编辑此角度") { select() }
                            .disabled(driver == nil || !(0.01...180).contains(abs(angle)))
                            .accessibilityIdentifier("curver.dial.edit")
                    }
                } footer: {
                    Text("正、负角度分别插值。0° 保留时间轴原姿。每次写入一个角度的全部控制点。")
                }
                if let key = stop { edit(key) }
                else if let tracks = track.dials {
                    Section("已写入的角度") {
                        ForEach(tracks,id:\.driver) { channel in
                            ForEach(channel.stops,id:\.angle) { key in
                                Button("\(vm.project.bone(channel.driver)?.name ?? "？") · \(key.angle.formatted())°") {
                                    driver = channel.driver; angle = key.angle; stop = key
                                    selected = 0
                                }
                            }
                        }
                    }
                }
                if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("智能曲线拨杆").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("关闭") { if stop != nil { discard = true } else { dismiss() } }
                }
                if stop != nil {
                    ToolbarItem(placement:.confirmationAction) {
                        Button("写入角度") { save(removing:false) }.accessibilityIdentifier("curver.dial.apply")
                    }
                }
            }
        }
        .interactiveDismissDisabled(stop != nil)
        .onAppear { revision = vm.revision; epoch = vm.documentEpoch; driver = choices.first?.id }
        .confirmationDialog("只移除这个角度？",isPresented:$confirmDelete) {
            Button("删除角度",role:.destructive) { save(removing:true) }
        }
        .confirmationDialog("放弃未保存的角度修改？",isPresented:$discard) {
            Button("放弃修改",role:.destructive) { stop = nil; status = "" }
        }
    }

    @ViewBuilder private func edit(_ key:CurverDialStop) -> some View {
        Section {
            Picker("控制点",selection:$selected) {
                ForEach(key.offsets.indices,id:\.self) { i in Text("第 \(i+1) 点").tag(i) }
            }
            if key.offsets.indices.contains(selected) {
                let xy = Binding<Vec2>(get:{ key.offsets.indices.contains(selected) ? key.offsets[selected] : .zero },
                                      set:{ point in if stop?.offsets.indices.contains(selected) == true { stop?.offsets[selected] = point } })
                HStack {
                    Text("偏移")
                    TextField("X",value:xy.x,format:.number).accessibilityLabel("偏移 X")
                    TextField("Y",value:xy.y,format:.number).accessibilityLabel("偏移 Y")
                }.keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder)
                let factor = Binding<Double>(get:{ key.factors.indices.contains(selected) ? key.factors[selected] : 1 },
                    set:{ value in if stop?.factors.indices.contains(selected) == true { stop?.factors[selected] = value } })
                HStack {
                    Text("宽度倍率")
                    Slider(value:factor,in:0.05...8)
                    TextField("倍率",value:factor,format:.number).frame(width:64).keyboardType(.decimalPad)
                }
                Picker("到达角度的缓动",selection:Binding(get:{key.easing},set:{stop?.easing = $0})) {
                    ForEach([Easing.linear,.easeIn,.easeOut,.easeInOut],id:\.self) { e in Text(e.displayName).tag(e) }
                }
            }
        } footer: {
            Text("偏移以曲线局部像素为单位，宽度原值乘倍率，再叠加其他驱动。写入后可在时间轴转动驱动骨查看实际变形。")
        }
        Button("放弃此角度的修改") { discard = true }
        if previous != nil {
            Button("删除此角度…",role:.destructive) { confirmDelete = true }.accessibilityIdentifier("curver.dial.delete")
        }
    }
    private func select() {
        selected = 0
        stop = previous ?? CurverDialStop(angle:angle,offsets:Array(repeating:.zero,count:count),
                                          factors:Array(repeating:1,count:count),easing:.linear)
    }
    private func save(removing:Bool) {
        guard vm.documentEpoch == epoch, vm.revision == revision, let driver, let key = stop else {
            status = "工程已更改，请关闭后重新打开。"; return
        }
        do {
            try vm.editCurverDial(layerID:layerID,index:index,driver:driver,angle:key.angle,
                                  offsets:removing ? nil : key.offsets,factors:removing ? nil : key.factors,easing:key.easing)
            dismiss()
        } catch { status = error.localizedDescription }
    }
}

/// Changes the mapping chart, not artwork topology or the posed curve.
private struct CurverSourceEditor: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID:UUID
    let index:Int
    let track:CurverTrack
    @State private var selected = 1
    @State private var points = [Vec2]()
    @State private var gains = [Double]()
    @State private var ease = Easing.linear
    @State private var hold = false
    @State private var revision = 0
    @State private var epoch:UUID?
    @State private var time = 0.0
    @State private var status = ""
    @State private var confirmDelete = false

    @State private var dragging: Int?
    @State private var dragFrame: Rect?
    private var draft: CurverAxisKey {
        CurverAxisKey(time:time,points:points,tensions:gains,easing:ease,hold:hold)
    }
    private var canApply: Bool {
        draft.valid(start:track.start,end:track.end,count:track.keys.first?.controls.count ?? 0)
    }
    private var exists:Bool { track.axisKeys?.contains(where:{abs($0.time-time)<1e-7}) == true }
    private var locked:Bool { selected == 0 || selected+1 == points.count }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(String(format:"原轴 %.3fs",time)).font(.caption.monospacedDigit())
                    if points.indices.contains(selected), gains.indices.contains(selected) {
                        if let layer = vm.project.layer(layerID), points.allSatisfy(VectorPointAnimation.valid) {
                            sourceCanvas(layer)
                            Text("拖动中间点修改橙色原轴。青色为输出控制线。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if !canApply { Text("原轴点须向前排列，不可交叉或过陡。").font(.caption).foregroundStyle(.red) }
                        Picker("原轴点",selection:$selected) {
                            ForEach(points.indices,id:\.self) { i in Text("第 \(i+1) 点").tag(i) }
                        }
                        HStack {
                            TextField("X",value:$points[selected].x,format:.number).accessibilityLabel("原轴点 X")
                            TextField("Y",value:$points[selected].y,format:.number).accessibilityLabel("原轴点 Y")
                        }.textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation).disabled(locked)
                        HStack {
                            Text("切线倍率")
                            Slider(value:$gains[selected],in:0.05...2).accessibilityIdentifier("curver.source.gain")
                            Text(String(format:"%.2f×",gains[selected])).monospacedDigit()
                        }
                    }
                    Toggle("保持到下一帧",isOn:$hold)
                    if !hold {
                        Picker("出帧缓动",selection:$ease) {
                            ForEach([Easing.linear,.easeIn,.easeOut,.easeInOut],id:\.self) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                    }
                    Button("将本帧设为原始绑定形状") { load(track.neutralAxis) }
                } footer: {
                    Text("首尾位置不动。中间各点须沿绑定轴向前排列。倍率 1 是默认曲率，不是画稿宽度。首次在非零时间写入时自动保留第 0 秒原姿。")
                }
                if exists {
                    Button("删除当前原轴帧…",role:.destructive) { confirmDelete = true }
                        .accessibilityIdentifier("curver.source.delete")
                }
                if track.sharedID != nil { Text("此次操作影响整组共享曲线。").font(.footnote) }
                if !status.isEmpty { Text(status).foregroundStyle(.red) }
            }
            .navigationTitle("原轴与曲率动画").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button(exists ? "更新此帧" : "写入此帧") { save(removing:false) }
                        .accessibilityIdentifier("curver.source.apply").disabled(!canApply)
                }
            }
        }
        .onAppear {
            epoch = vm.documentEpoch; revision = vm.revision; time = vm.currentTime
            load(track.sourceAxis(at:time) ?? track.neutralAxis)
        }
        .confirmationDialog("删除当前原轴帧？删去最后一帧会恢复静态绑定。",isPresented:$confirmDelete) {
            Button("删除原轴帧",role:.destructive) { save(removing:true) }
        }
    }

    /// Preview the same geometry sent to the renderer, without mutating the
    /// document or shortening the user's existing source-axis key list.
    private func sourceCanvas(_ layer: Layer) -> some View {
        let pose = vm.pose
        var sample = track
        sample.axisKeys = [draft]
        let spline = canApply ? CurverSpline(sample,pose:pose) : nil
        let axis = spline?.bindPath ?? points
        let posed = spline?.path ?? []
        var preview = layer
        if preview.curvers?.indices.contains(index) == true {
            preview.curvers?[index] = sample
        }
        let art = canApply ? VectorPointPose(layer:preview,pose:pose).flatMap { try? $0.renderedArt(layer:preview,pose:pose) } : nil
        let grid = canApply && layer.kind == .image ? try? CurverImageGrid(layer:preview,pose:pose) : nil
        let image = grid == nil ? nil : vm.project.assets.first { $0.id == layer.assetID }.flatMap { VectorRasterizer.image(fromBase64:$0.pngBase64) }
        let box = dragFrame ?? layer.bounds.union(Rect.bounding(points:axis + posed))
        return GeometryReader { geo in
            let k = 0.82 * min(geo.size.width / max(1,box.width),geo.size.height / max(1,box.height))
            let delta = Vec2(geo.size.width/2,geo.size.height/2) - box.center*k
            let screen: (Vec2)->CGPoint = { q in CGPoint(x:q.x*k+delta.x,y:q.y*k+delta.y) }
            Canvas { context, _ in
                context.withCGContext { cg in
                    cg.saveGState()
                    cg.translateBy(x:delta.x,y:delta.y)
                    cg.scaleBy(x:k,y:k)
                    if let art { for shape in art.shapes { VectorRasterizer.draw(shape,in:cg) } }
                    if let grid, let image { grid.drawPreview(image,in:cg) }
                    cg.restoreGState()
                }
                for (i,line) in [posed,axis].enumerated() {
                    guard let first = line.first else { continue }
                    var path = Path()
                    path.move(to:screen(first))
                    for q in line.dropFirst() { path.addLine(to:screen(q)) }
                    let ink: Color = i == 0 ? .cyan : (canApply ? .orange : .red)
                    context.stroke(path,with:.color(ink),lineWidth:2)
                }
                for i in points.indices {
                    let point = screen(points[i]), selectedPoint = i == selected
                    let r: CGFloat = selectedPoint ? 8 : 5
                    let dot = Path(ellipseIn:CGRect(x:point.x-r,y:point.y-r,width:2*r,height:2*r))
                    context.fill(dot,with:.color(selectedPoint ? .orange : .black))
                    context.stroke(dot,with:.color(.white),lineWidth:1.5)
                }
            }
            .background(Color(white:0.10)).clipShape(RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { event in
                guard k > 0 else { return }
                let start = (Vec2(event.startLocation.x,event.startLocation.y)-delta)/k
                guard let index = dragging ?? points.indices.min(by:{ points[$0].distance(to:start) < points[$1].distance(to:start) }),
                      points.indices.contains(index), dragging != nil || points[index].distance(to:start)*k <= 24 else { return }
                if dragging == nil { dragFrame = box; dragging = index; selected = index }
                guard index > 0 && index+1 < points.count else { return }
                let point = (Vec2(event.location.x,event.location.y)-delta)/k
                if VectorPointAnimation.valid(point) { points[index] = point }
            }.onEnded { _ in dragging = nil; dragFrame = nil })
        }
        .frame(height:190)
        .accessibilityIdentifier("curver.source.canvas")
        .accessibilityLabel("变形预览，亦可用下方坐标调整原轴")
    }

    private func load(_ key:CurverAxisKey) {
        points = key.points; gains = key.tensions; ease = key.easing; hold = key.hold
    }

    private func save(removing:Bool) {
        guard vm.documentEpoch == epoch && vm.revision == revision else { status = "工程已更新，请关闭后重试。"; return }
        do {
            try vm.editCurverAxis(layerID:layerID,index:index,time:time,points:removing ? nil : points,
                                   tensions:removing ? nil : gains,easing:ease,hold:hold)
            dismiss()
        } catch { status = error.localizedDescription }
    }
}
