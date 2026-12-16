import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Rasterization is shared with the Metal asset cache. Never embed imported file
/// bytes verbatim: rebuild the PNG from pixels without EXIF or a source filename.
private enum GLBArtwork {
    static func encode(_ p: Project, fbx:Bool, includeActions:Bool, includeMorphs:Bool) throws -> GLBExport.Output {
        let sources = p.assets.reduce(into: [UUID: String]()) { $0[$1.id] = $1.pngBase64 }
        func texture(_ layer:Layer) throws -> GLBExport.Texture {
            try autoreleasepool {
                let bitmap: VectorRasterizer.Raster?
                let effects = layer.effectSettings.sampled(at:0)
                switch layer.kind {
                case .vector:
                    bitmap = layer.vectorArt(at: 0).flatMap { VectorRasterizer.rasterize($0, effects: effects) }
                case .image:
                    let maxSide = min(2048, max(layer.bounds.width, layer.bounds.height) * 2)
                    let cg = layer.assetID.flatMap { sources[$0] }.flatMap { VectorRasterizer.image(fromBase64: $0) }
                    bitmap = cg.flatMap { VectorRasterizer.rasterize(image: $0, effects: effects, maxSide: maxSide, designSize:Vec2(layer.bounds.width,layer.bounds.height)) }
                case .text:
                    bitmap = layer.text.flatMap { VectorRasterizer.rasterizeText($0, bounds: layer.bounds, effects: effects) }
                default: bitmap = nil
                }
                guard let b = bitmap, let png = UIImage(cgImage: b.image).pngData() else {
                    throw GLBExport.Problem.texture(layer.name)
                }
                let size = Vec2(b.size.x + 2 * b.pad, b.size.y + 2 * b.pad)
                return GLBExport.Texture(png: png, bounds: Rect(center: layer.bounds.center, size: size))
            }
        }
        if fbx { return try FBXExport.encode(p,raster:texture) }
        return try GLBExport.encode(p,includeActions:includeActions,includeMorphs:includeMorphs,raster:texture)
    }
}

private struct GLBDocument: FileDocument {
    static var glbType: UTType { UTType(filenameExtension: "glb", conformingTo: .data) ?? .data }
    static var fbxType: UTType { UTType(filenameExtension: "fbx", conformingTo: .data) ?? .data }
    static var readableContentTypes: [UTType] { [glbType,fbxType] }
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct GLBExportSheet: View {
    @EnvironmentObject private var vm: AppModel
    @State private var artwork:Bool
    @State private var fbx:Bool
    @State private var includeActions:Bool
    @State private var includeMorphs:Bool
    @State private var hasOpened = false
    private let prepareOnOpen:Bool
    private var format:String { fbx ? "FBX" : "GLB" }

    init(fbx:Bool = false,artwork:Bool = true,includeActions:Bool = false,includeMorphs:Bool = false,prepareOnOpen:Bool = false) {
        _artwork = State(initialValue:artwork)
        _fbx = State(initialValue:fbx)
        _includeActions = State(initialValue:includeActions && !fbx)
        _includeMorphs = State(initialValue:includeMorphs && artwork && !fbx)
        self.prepareOnOpen = prepareOnOpen
    }

    @State private var job: Task<Void, Never>?
    @State private var output: GLBExport.Output?
    @State private var saving = false
    @State private var status: String?

    var body: some View {
        Form {
            Section {
                Text(vm.project.name).font(.headline)
                Text("\(vm.project.bones.count) 根骨骼 · \(vm.project.layers.count) 个图层 · \(vm.project.frameClock.label) fps")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("文件格式", selection: $fbx) {
                    Text("GLB").tag(false)
                    Text("FBX").tag(true)
                }.pickerStyle(.segmented).disabled(job != nil)
                    .onChange(of: fbx) { _, _ in includeActions = false; includeMorphs = false; output = nil; status = nil }
                Picker("导出内容", selection: $artwork) {
                    Text("贴图纸片动画").tag(true)
                    Text("骨架与指示网格").tag(false)
                }.pickerStyle(.segmented).disabled(job != nil)
                    .onChange(of: artwork) { _, value in
                        if !value { includeMorphs = false }; output = nil; status = nil
                    }
            } footer: {
                Text(artwork ? "导出有可见帧的矢量、文字和图片，包含离散换图及蒙皮。贴图取第 0 秒的画稿和图层效果，不包含后续效果键；不同层变换可能产生多套骨架。" :
                    "仅导出命名骨架、蓝色指示网格和逐帧动作，不包含用户的图片或文字。")
            }
            if !fbx && (includeActions || !vm.project.actionList.isEmpty) {
                Section {
                    Toggle("附带本地动作库（\(vm.project.actionList.count) 个）", isOn: $includeActions)
                        .disabled(job != nil).accessibilityIdentifier("glb.actions")
                        .onChange(of: includeActions) { _, _ in output = nil; status = nil }
                } footer: {
                    Text("开启后，主时间线和每个动作分别播放。会包含未使用的动作名、动画和仅在动作中显示的贴图。独立动作以第 0 帧为底，骨架模式不支持仅有图层键的动作。")
                }
            }
            if !fbx && artwork && (includeMorphs || vm.project.layers.contains(where: GLBExport.hasMorphSource)) {
                Section {
                    Toggle("附带矢量与三角笼形状键", isOn: $includeMorphs)
                        .disabled(job != nil).accessibilityIdentifier("glb.morphs")
                        .onChange(of: includeMorphs) { _, _ in output = nil; status = nil }
                } footer: {
                    Text("单条闭合纯色轮廓的逐点动画与智能修形会转为网格形状键。独立三角笼可带图片或静态矢量贴图。请避免叠加蒙皮、特效、描边、渐变或透视四角笼。")
                }
            }
            Section {
                if job != nil {
                    ProgressView("正在采样动作和打包…")
                    Button("取消生成", role: .cancel) { stop() }
                } else {
                    Button(output == nil ? "生成 " + format : "重新生成") { start() }
                        .accessibilityIdentifier(fbx ? "fbx.generate" : "glb.generate")
                    if let output {
                        Text("\(output.meshes) 个网格 · \(output.skeletons) 套骨架 · \(output.samples) 个采样时刻")
                        if output.actionCount > 0 { Text("Mainline Action + \(output.actionCount) 个独立动作") }
                        if output.morphTargets > 0 { Text("\(output.morphTargets) 个形状目标") }
                        Text(ByteCountFormatter.string(fromByteCount: Int64(output.data.count), countStyle: .file))
                        if output.skippedParticles > 0 || output.approximatedLayers > 0 {
                            Text("略过 \(output.skippedParticles) 个粒子层，\(output.approximatedLayers) 个图层含简化效果。")
                                .foregroundStyle(.orange)
                        }
                        Button("存储到“文件”…") { saving = true }.accessibilityIdentifier(fbx ? "fbx.save" : "glb.save")
                    }
                }
                if let status { Text(status).font(.footnote) }
            } footer: {
                Text("只在本机处理。导出会保留骨骼名称；贴图模式还会保留图层名称和图层完整画稿，包括被遮挡部分。分享前请检查。")
            }
            Section("交接说明") {
                Text((fbx ? "FBX 7.4 二进制" : "glTF 2.0 二进制") + "，200 像素为 1 米，Y 轴向上。按工程帧率烘焙，不保留控制器或约束。")
                Text("不含相机、背景色、声音、粒子、蒙版或矢量逐点变形。混合模式按普通处理；非零淡入淡出按峰值显示。只适合迁移动作和纸片，不是电影渲染或 .moho 文件。")
            }.font(.footnote)
        }
        .navigationTitle("导出 " + format)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard prepareOnOpen, !hasOpened else { return }
            hasOpened = true
            start()
        }
        .onDisappear { stop() }
        .onChange(of: vm.revision) { _, _ in
            stop(); output = nil; includeActions = false; includeMorphs = false; status = "工程已变化，请重新生成。"
        }
        .onChange(of: vm.docID) { _, _ in stop(); output = nil; includeActions = false; includeMorphs = false; status = nil }
        .fileExporter(isPresented: $saving, document: output.map { GLBDocument($0.data) },
                      contentType: fbx ? GLBDocument.fbxType : GLBDocument.glbType,
                      defaultFilename: (artwork ? "Animuse-Stage." : "Animuse-Rig.") + format.lowercased()) { result in
            switch result {
            case .success(let url): status = "已存储：\(url.lastPathComponent)"
            case .failure(let error): status = error.localizedDescription
            }
        }
    }

    private func stop() { job?.cancel(); job = nil }

    private func start() {
        guard job == nil else { return }
        guard !vm.renderQueue.isRunning, vm.exportTask == nil else {
            status = "请先等待当前导出完成。"; return
        }
        let snapshot = vm.project, withArt = artwork, withFBX = fbx, withActions = includeActions && !fbx
        let withMorphs = includeMorphs && withArt && !withFBX
        let revision = vm.revision, epoch = vm.documentEpoch
        output = nil
        status = nil
        job = Task { @MainActor in
            let worker = Task.detached(priority: .userInitiated) { () throws -> GLBExport.Output in
                if withArt { return try GLBArtwork.encode(snapshot,fbx:withFBX,includeActions:withActions,includeMorphs:withMorphs) }
                if withFBX { return try FBXExport.encode(snapshot) }
                return try GLBExport.encode(snapshot,includeActions:withActions)
            }
            do {
                let value = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled else { return }
                guard revision == vm.revision, epoch == vm.documentEpoch else {
                    job = nil; status = "工程已变化，请重新生成。"; return
                }
                output = value
            } catch {
                guard !Task.isCancelled else { return }
                status = error.localizedDescription
            }
            job = nil
        }
    }
}
