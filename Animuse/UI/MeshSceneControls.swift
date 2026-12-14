import SwiftUI

/// Edits a local value. Only MeshStageSheet's existing Apply/Update action
/// publishes the baked frames, with stale-document rejection and one undo.
struct MeshSceneControls: View {
    let project: Project
    let selected: UUID?
    @Binding var mesh: MeshStage
    @Binding var object: Int
    @Binding var corner: Int
    @Binding var frame: Int
    @Binding var dragging: Bool
    @Binding var message: String?
    let loadTexture: (UUID) -> Void
    @State private var tint = ""

    private var part: MeshStage.SceneObject? { try? mesh.sceneObject(object) }
    private var models: [Layer] {
        project.sortedLayers.filter { $0.id != selected && $0.meshStage?.objectCount == 1 }
    }
    private var images: [Layer] { project.sortedLayers.filter { $0.kind == .image && $0.assetID != nil } }

    var body: some View {
        Section {
            Menu("加入同一深度场") {
                Button("立方体") { append("cube") }
                Button("三棱柱") { append("prism") }
                Button("四角面片") { append("quad") }
                ForEach(models) { layer in
                    Button(layer.name) {
                        if let source = layer.meshStage { add(source) }
                    }
                }
            }
            .disabled(mesh.objectCount >= 16)
            .accessibilityIdentifier("mesh.scene.add")
            Picker("当前物体",selection: $object) {
                ForEach(0..<mesh.objectCount,id: \.self) { i in
                    Text(i == 0 ? "0 · 主体" : "\(i) · \((try? mesh.objectSource(i)) ?? "")").tag(i)
                }
            }
            .accessibilityIdentifier("mesh.scene.object")
            .onChange(of: object) { _,_ in corner = 0; tint = "" }
            if let part {
                DisclosureGroup("位置、旋转与缩放") {
                    transforms(object)
                    if object > 0 {
                        HStack {
                            TextField(part.color,text: $tint)
                                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                            Button("设色") { change { try $0.setObjectColor(object,color: tint) } }
                                .buttonStyle(.bordered)
                        }
                    }
                }
                texture(part)
                keys(part)
                if object > 0 {
                    Button("移除此物体",role: .destructive) {
                        do {
                            try mesh.setSceneValue(object: object,channel: "remove",value: 1)
                            object = 0; corner = 0; message = nil
                        } catch { message = error.localizedDescription }
                    }
                }
            }
            DisclosureGroup("透视相机与裁切") {
                transforms(-1)
                row(-1,"focal","焦距 / 画幅宽度",0.1...5)
                row(-1,"near","近裁切面",0.01...10)
                row(-1,"far","远裁切面",0.02...100)
            }
            .disabled(mesh.projectRadius != nil)
        } header: {
            Text("共享深度 · \(mesh.objectCount) / 16")
        } footer: {
            Text("复制单物体轨的几何与材质，不复制动画，也不隐藏原轨。+Y 向上，+Z 朝默认相机；物体各自归一至单位球。相机位移相对镜距，末帧增量在采样帧间线性插值。")
        }
    }

    private func transforms(_ id: Int) -> some View {
        Group {
            row(id,"x","位置 X",-20...20)
            row(id,"y","位置 Y",-20...20)
            row(id,"z","位置 Z",-20...20)
            row(id,"yaw","水平 Y°",-360...360)
            row(id,"pitch","俯仰 X°",-360...360)
            row(id,"roll","滚转 Z°",-360...360)
            if id >= 0 {
                row(id,"sx","缩放 X",0.01...10)
                row(id,"sy","缩放 Y",0.01...10)
                row(id,"sz","缩放 Z",0.01...10)
            }
            if mesh.frames > 1 {
                row(id,"dx","末帧偏移 X",-20...20)
                row(id,"dy","末帧偏移 Y",-20...20)
                row(id,"dz","末帧偏移 Z",-20...20)
                row(id,"spin","末帧增转 Y°",-1440...1440)
            }
        }
    }

    private func row(_ id: Int,_ key: String,_ title: String,_ range: ClosedRange<Double>) -> some View {
        let binding = Binding<Double>(get: { (try? mesh.sceneValue(object: id,channel: key)) ?? range.lowerBound },
                                      set: { value in change { try $0.setSceneValue(object: id,channel: key,value: value) } })
        return HStack {
            Text(title)
            Spacer()
            TextField(title,value: binding,format: .number.precision(.fractionLength(0...4)))
                .multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
                .accessibilityIdentifier("mesh.scene.\(id).\(key)")
            Stepper(title,value: binding,in: range,step: range.upperBound >= 360 ? 1.0 : 0.05)
                .labelsHidden()
        }
    }

    private func keys(_ part: MeshStage.SceneObject) -> some View {
        let isKey = part.pose.keys.contains { $0.vertex == corner && $0.frame == frame }
        return DisclosureGroup("逐帧变形 · \(part.pose.keys.count) 个顶点关键帧") {
            Toggle("在预览上拖动顶点",isOn: $dragging).accessibilityIdentifier("mesh.scene.drag")
            if mesh.frames > 1 { Stepper("帧 \(frame)",value: $frame,in: 0...max(0,mesh.frames-1)) }
            Stepper("顶点 \(corner)",value: $corner,in: 0...max(0,part.vertices.count-1))
            ForEach(0..<3,id: \.self) { i in
                let title = ["偏移 X","偏移 Y","偏移 Z"][i]
                let value = Binding<Double>(
                    get: { offset[i] },
                    set: { x in var v = offset; v[i] = x; key(v) }
                )
                HStack {
                    Text(title)
                    TextField(title,value: value,format: .number.precision(.fractionLength(0...5)))
                        .multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
                    Stepper(title,value: value,in: -20...20,step: 0.02).labelsHidden()
                }
            }
            if isKey { Button("删除此关键帧",role: .destructive) { key(nil) } }
            else { Button("固定当前形状") { key(offset) } }
            Text("改动会在当前帧写入关键帧。拖动保持视深；四角面片可直接拖四个角。首个关键帧前从静止形状过渡，末帧保持。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var offset: MeshStage.Point {
        (try? mesh.vertexOffset(object: object,vertex: corner,frame: frame)) ?? .zero
    }

    private func key(_ v: MeshStage.Point?) {
        change { try $0.setVertexKey(object: object,vertex: corner,frame: frame,offset: v) }
    }

    @ViewBuilder private func texture(_ part: MeshStage.SceneObject) -> some View {
        Toggle("半透明深度混合",isOn: Binding(
            get: { (try? mesh.sceneValue(object: object,channel: "blend")) == 1 },
            set: { on in change { try $0.setSceneValue(object: object,channel: "blend",value: on ? 1 : 0) } }
        )).accessibilityIdentifier("mesh.scene.blend")
        if part.pose.blendAlpha != nil {
            row(object,"opacity","材质不透明度",0...1)
            Text("按采样点深度合成，保留纹理透明度。关闭将恢复覆盖模式并重置不透明度。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if let atlas = part.pose.atlas {
            DisclosureGroup(atlas.automatic ? "盒式 UV · 纹理变换" : "OBJ UV · 纹理变换") {
                Text("\(atlas.points.count) 个 UV 坐标 · \(atlas.faces.filter { $0.x >= 0 }.count) / \(atlas.faces.count) 个面已展开")
                    .font(.footnote).foregroundStyle(.secondary)
                row(object,"uvx","U 偏移",-64...64)
                row(object,"uvy","V 偏移",-64...64)
                row(object,"uscale","U 倍率",0.01...32)
                row(object,"vscale","V 倍率",0.01...32)
                row(object,"uvturn","纹理旋转 °",-360...360)
                Toggle("纹理平铺",isOn: Binding(
                    get: { (try? mesh.sceneValue(object: object,channel: "tile")) == 1 },
                    set: { on in change { try $0.setSceneValue(object: object,channel: "tile",value: on ? 1 : 0) } }
                )).accessibilityIdentifier("mesh.scene.tile")
                Text("U 向右，V 向上。围绕纹理中心缩放、旋转后偏移。未平铺时取边缘色；没有 UV 的面仍按固有色照明。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } else if part.source != "quad" {
            Text("无 OBJ 纹理坐标。首次贴图将按各三角面的主方向生成盒式 UV，随顶点动画保持。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        Menu("贴图：从工程图像复制") {
            ForEach(images) { layer in
                Button(layer.name) { loadTexture(layer.id) }
            }
        }
        .disabled(images.isEmpty)
        .accessibilityIdentifier("mesh.scene.map")
        if let map = part.pose.map {
            Button("移除贴图 · \(map.width) × \(map.height)",role: .destructive) {
                change { try $0.setSurface(nil,on: object) }
            }
        }
        Text("仅嵌入式 PNG，最长边采样至 512。白色物体保留原色，其他颜色会染色；未开启混合时以四个子采样近似透明度。")
            .font(.footnote).foregroundStyle(.secondary)
    }

    private func change(_ body: (inout MeshStage) throws -> Void) {
        do {
            var m = mesh
            try body(&m)
            mesh = m; message = nil
        } catch { message = error.localizedDescription }
    }

    private func append(_ shape: String) {
        do {
            var other = try MeshStage.make(shape: shape,in: project)
            if shape != "quad" { other.color = "#F87947" }
            add(other)
        } catch { message = error.localizedDescription }
    }

    private func add(_ other: MeshStage) {
        do {
            try mesh.appendObject(other)
            object = mesh.objectCount-1
            message = nil
        } catch { message = error.localizedDescription }
    }
}

struct MeshSceneHandles: View {
    @Binding var mesh: MeshStage
    let object: Int
    @Binding var vertex: Int
    let frame: Int
    let stage: MeshStage.StageEye?
    @Binding var issue: String?

    var body: some View {
        let points = (try? mesh.handles(object: object,vertex: vertex,frame: frame,stage: stage)) ?? [:]
        return GeometryReader { proxy in
            let side = min(proxy.size.width,proxy.size.height)
            let dx = (proxy.size.width-side)/2, dy = (proxy.size.height-side)/2
            ForEach(points.keys.sorted(),id: \.self) { i in
                if let point = points[i] {
                    Circle().fill(vertex == i ? Color.orange : Color.cyan)
                        .frame(width: 13,height: 13).overlay(Circle().stroke(.white,lineWidth: 1.5))
                        .frame(width: 40,height: 40).contentShape(Rectangle())
                        .position(x: dx+CGFloat(point.x)*side,y: dy+CGFloat(point.y)*side)
                        .gesture(DragGesture(minimumDistance: 0,coordinateSpace: .named("MeshFilmGate"))
                            .onChanged { event in
                                guard side > 0 else { return }
                                vertex = i
                                let x = min(1,max(0,(event.location.x-dx)/side))
                                let y = min(1,max(0,(event.location.y-dy)/side))
                                do {
                                    try mesh.dragVertex(object: object,vertex: i,frame: frame,
                                                        target: Vec2(Double(x),Double(y)),stage: stage)
                                    issue = nil
                                } catch { issue = error.localizedDescription }
                            })
                        .accessibilityLabel("顶点 \(i)").accessibilityIdentifier("mesh.scene.handle.\(i)")
                }
            }
        }
        .coordinateSpace(name: "MeshFilmGate")
    }
}
