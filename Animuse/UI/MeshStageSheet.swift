import SwiftUI
import UniformTypeIdentifiers
import UIKit

private struct MeshOBJDocument: FileDocument {
    static var type: UTType { UTType(filenameExtension:"obj",conformingTo:.data) ?? .data }
    static var readableContentTypes: [UTType] { [type] }
    let data: Data
    init(_ bytes: Data) { data = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw MeshStage.Failure.input }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:data)
    }
}

struct MeshStageSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = "三维网格"
    @State private var mesh = MeshStage(source:"cube",vertices:[],triangles:[])
    @State private var selected: UUID?
    @State private var vertex = 0
    @State private var object = 0
    @State private var corner = 0
    @State private var dragging = false
    @State private var previewFrame = 0
    @State private var preview: UIImage?
    @State private var previewIssue: String?
    @State private var message: String?
    @State private var importing = false
    @State private var exporting = false
    @State private var document: MeshOBJDocument?
    @State private var job: Task<Void,Never>?
    @State private var loaded: UUID?
    @State private var revision = 0

    private struct Sample: Equatable {
        let mesh: MeshStage
        let frame: Int
    }
    private var tracks: [Layer] { vm.project.sortedLayers.filter { $0.meshStage != nil } }
    private var vectors: [Layer] { vm.project.sortedLayers.filter { $0.kind == .vector && $0.art?.isEmpty == false } }
    private var maxFrames: Int {
        let count = min(48,max(1,ceil(vm.project.duration*vm.project.frameRate)))
        return min(Int(count),12_582_912/(max(1,mesh.side)*max(1,mesh.side)))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing:0) {
                stage
                Form {
                    if let message { Text(message).font(.footnote).foregroundStyle(.red) }
                    sources
                    if !mesh.vertices.isEmpty {
                        Section("网格 · \(mesh.vertices.count) 顶点 / \(mesh.triangles.count) 面") {
                            TextField("轨道名称",text:$name).accessibilityIdentifier("mesh.name")
                            vertexEditor
                            if mesh.source != "obj" && mesh.source != "quad" {
                                slider(mesh.source == "lathe" ? "半径系数" : "厚度",depthValue,0.01...3,0.01)
                            }
                            Button("导出主体模型坐标 OBJ…") { exportOBJ() }.accessibilityIdentifier("mesh.export")
                            if mesh.scene != nil {
                                Button("导出全场景当前帧 OBJ…") { exportOBJ(scene: true) }
                                    .accessibilityIdentifier("mesh.scene.export")
                            }
                            Text("主体导出原始模型空间，全场景导出当前帧的变形与姿态。有 UV 图集时带纹理坐标，不含贴图文件、相机或动画。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        MeshSceneControls(project: vm.project,selected: selected,mesh: $mesh,
                                          object: $object,corner: $corner,frame: $previewFrame,
                                          dragging: $dragging,message: $message,loadTexture: loadTexture)
                        transform
                        animation
                    }
                }
                .disabled(job != nil)
            }
            .navigationTitle("三维网格")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(job == nil ? "取消" : "停止") { stop(); dismiss() }
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button(selected == nil ? "添加" : "更新") { apply() }
                        .disabled(job != nil || mesh.vertices.isEmpty || loaded == nil)
                        .accessibilityIdentifier("mesh.apply")
                }
            }
            .onAppear { initialize() }
            .onDisappear { stop() }
            .onChange(of:vm.documentEpoch) { _,_ in stop(); dismiss() }
            .onChange(of:mesh.frames) { _,f in
                previewFrame = min(previewFrame,f-1)
                if f == 1 { mesh.spin = 0 }
            }
            .task(id: Sample(mesh:mesh,frame:previewFrame)) { await refresh() }
            .fileImporter(isPresented:$importing,allowedContentTypes:[MeshOBJDocument.type]) { result in
                if case .success(let url) = result { loadOBJ(url) }
                else if case .failure(let error) = result { message = error.localizedDescription }
            }
            .fileExporter(isPresented:$exporting,document:document,contentType:MeshOBJDocument.type,
                          defaultFilename:"Animuse-mesh.obj") { result in
                if case .failure(let error) = result { message = error.localizedDescription }
            }
        }
    }

    private var stage: some View {
        ZStack {
            LinearGradient(colors:[Color(red:0.10,green:0.14,blue:0.24),Color(red:0.04,green:0.05,blue:0.1)],
                           startPoint:.topLeading,endPoint:.bottomTrailing)
            if let preview {
                Image(uiImage:preview).resizable().scaledToFit()
                    .accessibilityLabel("三维局部透视预览").accessibilityIdentifier("mesh.preview")
            } else if let previewIssue {
                Text(previewIssue).font(.footnote).foregroundStyle(.white).padding()
            } else { ProgressView().tint(.white) }
            if dragging && job == nil {
                let eye = try? mesh.stageEye(frame:previewFrame,root:vm.project.layer(selected),in:vm.project)
                MeshSceneHandles(mesh: $mesh,object: object,vertex: $corner,frame: previewFrame,stage:eye,issue: $message)
            }
            if job != nil {
                ProgressView("正在处理…").padding().background(.regularMaterial,in:Capsule())
            }
        }
        .frame(height:184)
    }

    private var sources: some View {
        Section {
            if !tracks.isEmpty {
                Menu("编辑已有三维轨…") {
                    ForEach(tracks) { layer in
                        Button(layer.name) { choose(layer) }
                    }
                }
            }
            HStack {
                Button("立方体") { build("cube") }.buttonStyle(.bordered).accessibilityIdentifier("mesh.cube")
                Button("三棱柱") { build("prism") }.buttonStyle(.bordered)
                Menu("矢量立体化") {
                    ForEach(vectors) { layer in
                        Menu(layer.name) {
                            Button("挤出") { build("extrude",layer:layer.id) }
                            Button("绕左缘旋压") { build("lathe",layer:layer.id) }
                            Button("沿形心充气") { build("inflate",layer:layer.id) }
                        }
                    }
                }
                .disabled(vectors.isEmpty)
                .accessibilityIdentifier("mesh.extrude")
            }
            Button("新建四角透视面片") { build("quad") }.accessibilityIdentifier("mesh.quad")
            Button("从“文件”选取 OBJ…") { importing = true }.accessibilityIdentifier("mesh.import")
            if selected != nil {
                Button("保留原轨，改为新建") { selected = nil; name = newName() }
            }
        } footer: {
            Text("立体化读取首个形状的单个闭合轮廓，不改原图。OBJ 限 2 MiB，保留几何和 UV；不打开外部材质库或纹理。选择新来源会替换此处的草稿。")
        }
    }

    private var depthValue: Binding<Double> {
        Binding(get:{ mesh.depth },set:{ value in
            var m = mesh
            do { try m.adjustDepth(value); mesh = m }
            catch { message = error.localizedDescription }
        })
    }

    private var vertexEditor: some View {
        DisclosureGroup("编辑顶点") {
            Stepper("顶点 \(vertex+1)",value:$vertex,in:0...max(0,mesh.vertices.count-1))
            ForEach(0..<3,id:\.self) { axis in
                let title = ["X","Y","Z"][axis]
                HStack {
                    Text(title)
                    TextField(title,value:Binding(
                        get:{ mesh.vertices.indices.contains(vertex) ? mesh.vertices[vertex][axis] : 0.0 },
                        set:{ value in
                            if mesh.vertices.indices.contains(vertex) && abs(value) <= 1e8 {
                                mesh.vertices[vertex][axis] = value
                            }
                        }),format:.number.precision(.fractionLength(0...8)))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.numbersAndPunctuation)
                        .accessibilityIdentifier("mesh.vertex." + title)
                }
            }
        }
    }

    private var transform: some View {
        Section("全场景转台与主体材质") {
            slider("水平旋转 Y",$mesh.yaw,-360...360,1)
            slider("俯仰 X",$mesh.pitch,-360...360,1)
            slider("滚转 Z",$mesh.roll,-360...360,1)
            Toggle("按工程三维镜头逐帧取样",isOn: Binding(get: { mesh.projectRadius != nil },set: { on in
                mesh.projectRadius = on ? 0.24 : nil
                if !on { mesh.projectPupil = nil }
                dragging = false
            }))
            .accessibilityIdentifier("mesh.projectCamera")
            if mesh.projectRadius != nil {
                slider("模型半径 / 投影片宽",Binding(get: { mesh.projectRadius ?? 0.24 },
                    set: { mesh.projectRadius = $0 }),0.01...0.48,0.01)
                Toggle("网格内三维景深",isOn: Binding(get: { mesh.projectPupil == true },
                    set: { mesh.projectPupil = $0 ? true : nil }))
                    .accessibilityIdentifier("mesh.projectPupil")
                if mesh.projectPupil == true {
                    Text("先启用摄影景深。每条光线分别判定前后遮挡；改动焦点、光圈或机位后需重新更新。取样超限时请缩短帧数或降低分辨率。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("预览为投影片。启用工程三维摄影机后，按下方帧数从第 0 帧取样。画布再叠加偏航、俯仰、滚转和视角。普通画布改动机位或轨道后请重新更新。立体输出按各眼重投影；最后一张网格姿势保持。")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                slider("镜距",$mesh.distance,1.5...10,0.05)
                Text("局部透视使用独立镜距。镜头靠得太近时会裁边；工程相机作用于整个投影层。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            slider("主光方向",$mesh.light,-180...180,1)
            HStack {
                Text("主体颜色")
                TextField("#RRGGBB",text:$mesh.color)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .multilineTextAlignment(.trailing).accessibilityIdentifier("mesh.color")
            }
        }
    }

    private func resize(side: Int, frames: Int) {
        var draft = mesh
        draft.side = side
        draft.frames = min(frames,12_582_912/(side*side))
        if draft.frames == 1 { draft.spin = 0 }
        do {
            try draft.validate()
            mesh = draft; message = nil
        } catch { message = "请先移除超出新帧数的顶点关键帧或清零末帧增量，再修改帧数或分辨率。" }
    }

    private var animation: some View {
        Section {
            Picker("投影像素",selection:Binding(get: { mesh.side },set: { resize(side: $0,frames: mesh.frames) })) {
                ForEach([192,256,384,512,768,1024],id:\.self) { n in Text("\(n) × \(n)").tag(n) }
            }
            Stepper("投影 \(mesh.frames) 帧",value:Binding(get: { mesh.frames },set: { resize(side: mesh.side,frames: $0) }),in:1...maxFrames)
                .accessibilityIdentifier("mesh.frames")
            if mesh.frames > 1 {
                slider("绕 Y 总转角",$mesh.spin,-1440...1440,1)
                Stepper("预览第 \(previewFrame) 帧",value:$previewFrame,in:0...(mesh.frames-1))
            }
        } header: { Text("转台动画 · \(vm.project.frameClock.label) fps") }
        footer: {
            Text("从第 0 帧开始，最后一帧保持。同一场景的物体共享深度缓冲并生成透明图片，最多 48 帧，分辨率越高可用帧数越少。保存网格后可重新投影；不同轨之间不共享深度。")
        }
    }

    private func slider(_ label: String,_ value: Binding<Double>,_ limits: ClosedRange<Double>,_ step: Double) -> some View {
        VStack(alignment:.leading) {
            LabeledContent(label,value:value.wrappedValue.formatted(.number.precision(.fractionLength(0...2))))
                .font(.subheadline.monospacedDigit())
            Slider(value:value,in:limits,step:step).accessibilityLabel(label)
        }
    }

    private func initialize() {
        guard loaded == nil else { return }
        vm.pause()
        loaded = vm.documentEpoch; revision = vm.revision
        if let l = vm.project.layer(vm.selection.layerID) {
            if l.meshStage != nil { choose(l); return }
            if let parent = vm.project.layer(l.parentID), parent.meshStage != nil { choose(parent); return }
        }
        build("cube")
    }

    private func newName() -> String {
        let names = Set(vm.project.layers.map(\.name))
        var i = 1
        while names.contains("三维网格 \(i)") { i += 1 }
        return "三维网格 \(i)"
    }
    private func choose(_ layer: Layer) {
        guard let model = layer.meshStage else { return }
        mesh = model; selected = layer.id; name = layer.name
        vertex = 0; previewFrame = 0; message = nil; object = 0; corner = 0; dragging = false
    }
    private func start(_ model: MeshStage) {
        mesh = model; selected = nil; name = newName()
        vertex = 0; previewFrame = 0; message = nil; object = 0; corner = 0; dragging = false
    }
    private func build(_ shape: String,layer: UUID? = nil) {
        do { start(try MeshStage.make(shape:shape,vector:layer,depth:shape == "cube" ? 1 : 0.4,in:vm.project)) }
        catch { message = error.localizedDescription }
    }
    private func exportOBJ(scene: Bool = false) {
        do {
            let data = try scene ? mesh.exportSceneOBJ(frame: previewFrame) : mesh.exportOBJ()
            document = MeshOBJDocument(data); exporting = true
        }
        catch { message = error.localizedDescription }
    }

    private func stop() { job?.cancel(); job = nil }
    private func apply() {
        guard let loaded,job == nil else { return }
        message = nil
        job = Task { @MainActor in
            defer { job = nil }
            do {
                try await vm.publishMesh(mesh,name:name,replacing:selected,epoch:loaded,version:revision)
                dismiss()
            } catch is CancellationError { return }
            catch { message = error.localizedDescription }
        }
    }
    private func loadTexture(_ id: UUID) {
        guard job == nil else { return }
        let snapshot = vm.project, current = mesh, index = object
        message = nil
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let surface = try await Self.decodeTexture(id,project: snapshot)
                try Task.checkCancellation()
                guard mesh == current, object == index, vm.project == snapshot else {
                    throw AppModel.MeshPublicationError.edited
                }
                try mesh.setSurface(surface,on: index)
            } catch is CancellationError { return }
            catch { message = error.localizedDescription }
        }
    }
    private nonisolated static func decodeTexture(_ id: UUID,project: Project) async throws -> MeshStage.Surface {
        try Task.checkCancellation()
        return try MeshStage.Surface.snapshot(id,in: project)
    }
    private func loadOBJ(_ url: URL) {
        guard job == nil else { return }
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let loaded = try await Self.readOBJ(url)
                try Task.checkCancellation()
                start(loaded)
            } catch is CancellationError { return }
            catch { message = error.localizedDescription }
        }
    }
    private nonisolated static func readOBJ(_ url: URL) async throws -> MeshStage {
        try Task.checkCancellation()
        guard url.isFileURL else { throw MeshStage.Failure.input }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let attrs = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
        guard attrs.isRegularFile == true, let count = attrs.fileSize, (1...MeshStage.maximumBytes).contains(count)
        else { throw MeshStage.Failure.limit }
        let reader = try FileHandle(forReadingFrom:url)
        defer { try? reader.close() }
        guard let bytes = try reader.read(upToCount:MeshStage.maximumBytes+1),bytes.count == count
        else { throw MeshStage.Failure.limit }
        return try MeshStage.obj(bytes)
    }
    @MainActor private func refresh() async {
        guard !mesh.vertices.isEmpty else { return }
        do {
            try await Task.sleep(nanoseconds:75_000_000)
            let bytes = try await Self.makePreview(mesh,frame:previewFrame,selected:selected,project:vm.project)
            try Task.checkCancellation()
            preview = UIImage(data:bytes); previewIssue = nil
        } catch is CancellationError { return }
        catch { if !Task.isCancelled { preview = nil; previewIssue = error.localizedDescription } }
    }
    private nonisolated static func makePreview(_ source: MeshStage,frame: Int,selected: UUID?,project: Project) async throws -> Data {
        var budget = 16_000_000
        let camera = try source.stageEye(frame:frame,root:project.layer(selected),in:project)
        return try source.png(frame:frame,side:256,remaining:&budget,camera:camera)
    }
}
