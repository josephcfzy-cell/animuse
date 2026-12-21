import SwiftUI
import UIKit

struct WarpCageButton: View {
    @EnvironmentObject private var vm: AppModel
    let layer: Layer
    @State private var presented = false
    @State private var showMagnet = false

    var body: some View {
        Button { vm.pause(); presented = true } label: {
            Label(layer.warpCage == nil ? "三角变形网格…" : "编辑变形网格…",systemImage:"square.grid.3x3")
        }
        .font(.caption)
        .buttonStyle(.bordered)
        .accessibilityIdentifier("cage.open")
        .sheet(isPresented:$presented) { WarpCageSheet(layerID:layer.id).environmentObject(vm) }
        if layer.warpCage != nil {
            Button { vm.pause(); showMagnet = true } label: {
                Label("网格连续磁笔…",systemImage:"pencil.tip")
            }.font(.caption).buttonStyle(.bordered).accessibilityIdentifier("cage.magnet")
                .sheet(isPresented:$showMagnet) { VectorAuthoringSheet(layerID:layer.id,mesh:true).environmentObject(vm) }
        }
    }
}

/// A local transaction: geometry, topology and bone assignment enter history
/// together. Scrubbing an uncommitted change never silently drops it.
private struct WarpCageSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID
    @State private var mesh: WarpCage?
    @State private var saved: WarpCage?
    @State private var epoch: UUID?
    @State private var revision = 0
    @State private var pin = 4
    @State private var face = 0
    @State private var edge = 0
    @State private var dragging: Int?
    @State private var bindMode = false
    @State private var zoom = 0.8
    @State private var status = ""
    @State private var discard = false
    @State private var remove = false
    @State private var customTopology = "0.5,0.5 | 0,2,4 2,3,4 3,1,4 1,0,4"
    private var edited: Bool { mesh != saved }
    private var track: WarpCage? { vm.project.layer(layerID)?.warpCage }
    private var hasKey: Bool { track?.keys.contains { abs($0.time-vm.currentTime) < 1e-7 } == true }

    var body: some View {
        NavigationStack {
            Form {
                if let layer = vm.project.layer(layerID), let mesh, let key = mesh.sample(at:vm.currentTime) {
                    Section {
                        HStack {
                            Text(layer.name).lineLimit(1)
                            Spacer()
                            Text(vm.frameLabel).monospacedDigit()
                        }
                        canvas(layer,mesh,key)
                        HStack {
                            Text("缩放")
                            Slider(value:$zoom,in:0.15...1.5)
                            Button("适配") { zoom = 0.8 }.buttonStyle(.borderless)
                        }.font(.caption)
                        transport
                        if edited { Button("放弃未写入的修改") { load() } }
                        if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
                    } footer: {
                        Text("拖点变形，点面选中三角形。青色为网格，黄色为选中点，紫色为绑骨点。预览局部空间，位于曲线变形、沿径和特效之前。")
                    }
                    vertexPanel(mesh,key)
                    topologyPanel(mesh)
                    if track != nil {
                        Section {
                            Button("删除当前网格帧",role:.destructive) { erase(single:true) }
                                .disabled(edited || !hasKey || mesh.keys.count <= 1)
                                .accessibilityIdentifier("cage.dropKey")
                            Button("移除变形网格…",role:.destructive) { remove = true }
                                .disabled(edited).accessibilityIdentifier("cage.remove")
                        }
                    }
                } else { Text(status.isEmpty ? "当前图层无法使用网格。" : status) }
            }
            .navigationTitle("变形网格")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("关闭") { if edited { discard = true } else { dismiss() } }
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button("写入") { commit() }.disabled(mesh == nil)
                        .accessibilityIdentifier("cage.apply")
                }
            }
        }
        .onAppear { load() }
        .interactiveDismissDisabled(edited)
        .confirmationDialog("移除这个网格及全部绑定和关键帧？",isPresented:$remove) {
            Button("移除网格",role:.destructive) { erase(single:false) }
        }
        .confirmationDialog("放弃未写入的修改？",isPresented:$discard) {
            Button("放弃并关闭",role:.destructive) { dismiss() }
        }
    }

    @ViewBuilder private var transport: some View {
        HStack {
            Button { scrub(vm.currentTime-1/max(1,vm.project.frameRate)) } label: { Image(systemName:"backward.frame") }
                .accessibilityLabel("上一帧")
            Slider(value:Binding(get:{vm.currentTime},set:{ t in
                let rate = max(1,vm.project.frameRate)
                scrub((t*rate).rounded()/rate)
            }),in:0...max(0.001,vm.project.duration)).accessibilityIdentifier("cage.time")
            Button { scrub(vm.currentTime+1/max(1,vm.project.frameRate)) } label: { Image(systemName:"forward.frame") }
                .accessibilityLabel("下一帧")
        }.buttonStyle(.plain).disabled(edited)
        if let track {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(track.keys,id:\.time) { key in
                        Button(String(format:"%.3fs",key.time)) { scrub(key.time) }
                            .buttonStyle(.bordered)
                            .tint(abs(vm.currentTime-key.time) < 1e-7 ? .orange : .blue)
                    }
                }
            }.disabled(edited).font(.caption.monospacedDigit())
        }
    }

    @ViewBuilder private func vertexPanel(_ m:WarpCage, _ k:WarpCageKey) -> some View {
        Section {
            Stepper("顶点 #\(pin) / \(m.rest.count-1)",value:$pin,in:0...(m.rest.count-1))
                .accessibilityIdentifier("cage.pin")
            Toggle("编辑原始网格 / UV",isOn:$bindMode).accessibilityIdentifier("cage.bindMode")
            if m.rest.indices.contains(pin) {
                let active = pin
                if bindMode {
                    let locked = m.perimeter.contains(active)
                    coordinates("原始位置",value:m.rest[active]) { point in
                        update { try $0.rebind(vertex:active,local:point) }
                    }.disabled(locked)
                    if locked { Text("外轮廓的 UV 固定；请选择内部点。").font(.footnote) }
                } else {
                    coordinates("位移",value:k.controls[active]-m.rest[active]) { delta in
                        guard active == pin else { return }
                        editKey { $0.controls[active] = m.rest[active]+delta }
                    }
                    Button("还原此点位移") {
                        guard active == pin else { return }
                        editKey { $0.controls[active] = m.rest[active] }
                    }
                    Picker("绑定骨骼",selection:Binding<UUID?>(get:{m.bones[active]},set:{ bone in
                        update { draft in
                            guard draft.bones.indices.contains(active) else { throw WarpCageError.vertex }
                            draft.bones[active] = bone
                        }
                    })) {
                        Text("无").tag(nil as UUID?)
                        ForEach(vm.project.bones) { item in Text(item.name).tag(Optional(item.id)) }
                    }.accessibilityIdentifier("cage.bone")
                    Toggle("保持至下一帧",isOn:Binding(get:{k.hold},set:{ value in editKey { $0.hold = value } }))
                    if !k.hold {
                        Picker("出帧缓动",selection:Binding(get:{k.easing},set:{ ease in editKey { $0.easing = ease } })) {
                            ForEach([Easing.linear,.easeIn,.easeOut,.easeInOut],id:\.self) { Text($0.displayName).tag($0) }
                        }
                    }
                    Button("在当前时间加网格帧") { editKey { _ in } }.accessibilityIdentifier("cage.addKey")
                }
            }
        } header: { Text("控制点") } footer: {
            Text("位移相对于原始位置。绑定和原始位置作用于全部帧；移动 UV 会保留每一帧的位移。")
        }
    }

    private func coordinates(_ title:String,value:Vec2,apply:@escaping (Vec2)->Void) -> some View {
        HStack {
            Text(title)
            TextField("X",value:Binding(get:{value.x},set:{ apply(Vec2($0,value.y)) }),format:.number)
                .accessibilityLabel(title+" X").accessibilityIdentifier("cage.x")
            TextField("Y",value:Binding(get:{value.y},set:{ apply(Vec2(value.x,$0)) }),format:.number)
                .accessibilityLabel(title+" Y").accessibilityIdentifier("cage.y")
        }.textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation).monospacedDigit()
    }

    @ViewBuilder private func topologyPanel(_ m:WarpCage) -> some View {
        Section {
            if track == nil {
                Stepper("列数 \(m.columns)",value:Binding(get:{m.columns},set:{ reset($0,m.rows) }),in:1...16)
                    .disabled(edited).accessibilityIdentifier("cage.columns")
                Stepper("行数 \(m.rows)",value:Binding(get:{m.rows},set:{ reset(m.columns,$0) }),in:1...16)
                    .disabled(edited).accessibilityIdentifier("cage.rows")
            }
            if track == nil {
                DisclosureGroup("自定义三角拓扑") {
                    Text("先输入归一化内部点，再输入竖线 | 和三角面。四角 0 左上、1 右上、2 左下、3 右下；内部点从 4 开始。")
                        .font(.caption).foregroundStyle(.secondary)
                    TextEditor(text:$customTopology).frame(minHeight:100)
                        .font(.caption.monospaced()).autocorrectionDisabled()
                        .accessibilityIdentifier("cage.custom.text")
                    Button("预览自定义拓扑") {
                        guard let layer = vm.project.layer(layerID) else { return }
                        do {
                            let next = try WarpCage.custom(bounds:layer.bounds,text:customTopology)
                            _ = try WarpCageField(next,pose:vm.pose)
                            mesh = next; pin = 4; face = 0; edge = 0; status = ""
                        } catch { status = error.localizedDescription }
                    }.accessibilityIdentifier("cage.custom.preview")
                }.disabled(edited)
            }
            Text("\(m.columns)×\(m.rows) 初始网格 · \(m.rest.count) 点 · \(m.triangles.count/3) 面").font(.caption)
            if m.isPerspectiveQuad {
                Text("四角透视：对角线相交于画面中心的投影。插点会改用分片三角形。").font(.caption)
            } else {
                Text("新建时选择 1 列、1 行可使用四角透视。").font(.caption)
            }
            Stepper("三角面 #\(face)",value:$face,in:0...(m.triangles.count/3-1))
            if (0..<(m.triangles.count/3)).contains(face) {
                let f = 3*face
                Picker("选中边",selection:$edge) {
                    ForEach(0..<3,id:\.self) { i in
                        Text("\(m.triangles[f+i]) ↔ \(m.triangles[f+(i+1)%3])").tag(i)
                    }
                }.pickerStyle(.segmented)
                Button("翻转选中边") {
                    update { try $0.flip(vertex:m.triangles[f+edge],other:m.triangles[f+(edge+1)%3]) }
                }.accessibilityIdentifier("cage.flip")
                Button("在面中心插点") {
                    update { try $0.split(face:face,u:1.0/3.0,v:1.0/3.0) }
                    if let count = mesh?.rest.count, count > m.rest.count { pin = count-1 }
                }.disabled(m.rest.count >= 512).accessibilityIdentifier("cage.split")
            }
        } header: { Text("三角拓扑") } footer: {
            Text("插点会在全部姿态中插值，混合绑定处的新点默认无骨骼。仅凸四边形公共边可翻转；禁止塌陷及翻面。")
        }
    }

    private func update(_ change:(inout WarpCage) throws -> Void) {
        guard var m = mesh else { return }
        do {
            try change(&m)
            _ = try WarpCageField(m,pose:vm.pose)
            mesh = m; status = ""
        } catch { status = error.localizedDescription }
    }
    private func editKey(_ change:(inout WarpCageKey)->Void) {
        update { m in
            guard var key = m.sample(at:vm.currentTime), key.controls.indices.contains(pin) else { throw WarpCageError.key }
            key.time = vm.currentTime; key.curveWindow = nil
            change(&key); m.put(key)
        }
    }
    private func reset(_ cols:Int,_ rows:Int) {
        guard let layer = vm.project.layer(layerID) else { return }
        do {
            mesh = try WarpCage(bounds:layer.bounds,columns:cols,rows:rows)
            pin = (rows/2)*(cols+1)+cols/2; face = 0; edge = 0; saved = mesh; status = ""
        } catch { status = error.localizedDescription }
    }
    private func load() {
        revision = vm.revision; epoch = vm.documentEpoch; status = ""; dragging = nil
        if let track {
            mesh = track; saved = track; pin = min(pin,track.rest.count-1); face = min(face,track.triangles.count/3-1)
        } else { mesh = nil; saved = nil; reset(2,2) }
    }
    private func scrub(_ t:Double) {
        vm.pause(); vm.scrub(to:t); load()
    }
    private func unchanged() -> Bool {
        guard vm.revision == revision && vm.documentEpoch == epoch else {
            load(); status = "工程已更改，请重新调整。"; return false
        }
        return true
    }
    private func erase(single:Bool) {
        guard unchanged() else { return }
        do {
            try vm.removeWarpCage(layerID:layerID,time:single ? vm.currentTime : nil)
            load()
        } catch { status = error.localizedDescription }
    }
    private func commit() {
        guard unchanged(), let mesh else { return }
        do {
            try vm.installWarpCage(layerID:layerID,mesh:mesh,at:vm.currentTime)
            load(); status = "网格已写入，可拖动时间尺继续编辑。"
        } catch { status = error.localizedDescription }
    }
}

private extension WarpCageSheet {
    func canvas(_ layer:Layer, _ m:WarpCage, _ k:WarpCageKey) -> some View {
        let pose = vm.pose
        let bounds = m.bounds
        var preview = layer
        preview.warpCage = bindMode ? nil : m
        preview.curvers = nil; preview.pathFollow = nil
        if bindMode { preview.boundBoneIDs = []; preview.weightOverrides = nil }
        let handles = bindMode ? m.rest : m.bones.indices.map { i in
            m.bones[i].map { pose.skinMatrix(forBone:$0).apply(k.controls[i]) } ?? k.controls[i]
        }
        let art = VectorPointPose(layer:preview,pose:pose).flatMap { try? $0.renderedArt(layer:preview,pose:pose) }
        let grid = layer.kind == .image ? try? CurverImageGrid(layer:preview,pose:pose) : nil
        let bitmap = grid == nil ? nil : vm.project.assets.first(where:{$0.id == layer.assetID}).flatMap {
            VectorRasterizer.image(fromBase64:$0.pngBase64)
        }
        return GeometryReader { region in
            let scale = zoom*min(region.size.width/max(1,bounds.width),region.size.height/max(1,bounds.height))
            let shift = Vec2(region.size.width/2,region.size.height/2)-bounds.center*scale
            Canvas { context,_ in
                context.withCGContext { cg in
                    cg.saveGState(); cg.translateBy(x:shift.x,y:shift.y); cg.scaleBy(x:scale,y:scale)
                    if let art { for shape in art.shapes { VectorRasterizer.draw(shape,in:cg) } }
                    if let grid, let bitmap { grid.drawPreview(bitmap,in:cg) }
                    cg.restoreGState()
                }
                let points = handles.map { CGPoint(x:$0.x*scale+shift.x,y:$0.y*scale+shift.y) }
                drawOverlay(&context,m,points)
            }
            .background(Color(white:0.09),in:RoundedRectangle(cornerRadius:12))
            .clipShape(RoundedRectangle(cornerRadius:12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { gesture in
                guard scale > 0 else { return }
                let source = (Vec2(gesture.startLocation.x,gesture.startLocation.y)-shift)/scale
                let target = (Vec2(gesture.location.x,gesture.location.y)-shift)/scale
                guard let i = dragging ?? handles.indices.min(by:{ handles[$0].distance(to:source) < handles[$1].distance(to:source) }),
                      handles.indices.contains(i), dragging != nil || handles[i].distance(to:source)*scale < 16 else {
                    selectFace(m,handles,source); return
                }
                dragging = i; pin = i
                guard target.distance(to:source)*scale > 1 else { return }
                if bindMode {
                    update { try $0.rebind(vertex:i,local:target) }
                } else {
                    let matrix = m.bones[i].map { pose.skinMatrix(forBone:$0) } ?? .identity
                    if abs(matrix.a*matrix.d-matrix.b*matrix.c) > 1e-8 {
                        editKey { $0.controls[i] = matrix.inverted.apply(target) }
                    }
                }
            }.onEnded { _ in dragging = nil })
        }
        .frame(height:235)
        .accessibilityIdentifier("cage.canvas")
        .accessibilityLabel("三角变形网格预览")
    }

    func selectFace(_ m:WarpCage,_ pts:[Vec2],_ p:Vec2) {
        for f in 0..<(m.triangles.count/3) {
            let ids = Array(m.triangles[(3*f)..<(3*f+3)])
            let inside = (0..<3).allSatisfy { j -> Bool in
                let a = pts[ids[j]], b = pts[ids[(j+1)%3]]
                return (b-a).perpendicular.dot(p-a) <= 0.00001
            }
            if inside { face = f; return }
        }
    }

    func drawOverlay(_ context:inout GraphicsContext, _ m:WarpCage,_ pts:[CGPoint]) {
        var wire = Path()
        for f in 0..<(m.triangles.count/3) {
            let i = 3*f
            var tri = Path()
            tri.move(to:pts[m.triangles[i]])
            tri.addLine(to:pts[m.triangles[i+1]])
            tri.addLine(to:pts[m.triangles[i+2]])
            tri.closeSubpath()
            wire.addPath(tri)
            if f == face { context.fill(tri,with:.color(.orange.opacity(0.25))) }
        }
        context.stroke(wire,with:.color(.cyan.opacity(0.8)),lineWidth:0.8)
        if (0..<(m.triangles.count/3)).contains(face) {
            var seam = Path()
            seam.move(to:pts[m.triangles[face*3+edge]])
            seam.addLine(to:pts[m.triangles[face*3+(edge+1)%3]])
            context.stroke(seam,with:.color(.yellow),lineWidth:2.5)
        }
        for i in pts.indices {
            let radius: CGFloat = i == pin ? 6 : pts.count > 80 ? 2 : 4
            let dot = Path(ellipseIn:CGRect(x:pts[i].x-radius,y:pts[i].y-radius,width:radius*2,height:radius*2))
            let color:Color = i == pin ? .yellow : m.bones[i] == nil ? .cyan : .purple
            context.fill(dot,with:.color(color)); context.stroke(dot,with:.color(.white),lineWidth:1)
        }
    }
}
