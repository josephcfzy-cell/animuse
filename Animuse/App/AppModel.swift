import SwiftUI
import Combine
import UIKit
import MetalKit
import AVFoundation
import UniformTypeIdentifiers

enum Selection: Hashable {
    case none, bone(UUID), layer(UUID)
    var boneID: UUID? { if case .bone(let id) = self { return id }; return nil }
    var layerID: UUID? { if case .layer(let id) = self { return id }; return nil }
}

enum Tool: String, CaseIterable, Identifiable {
    case rotate, ik, move, draw, points, weight, scatter, pan
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .rotate: return "arrow.triangle.2.circlepath"
        case .ik: return "hand.draw"
        case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        case .draw: return "pencil.tip"
        case .points: return "selectionpin.in.out"
        case .weight: return "paintpalette"
        case .scatter: return "sparkles"
        case .pan: return "hand.raised"
        }
    }
    var title: String {
        switch self {
        case .rotate: return "旋转"
        case .ik: return "IK"
        case .move: return "移动"
        case .draw: return "画笔"
        case .points: return "点编辑"
        case .weight: return "权重"
        case .scatter: return "散布"
        case .pan: return "平移"
        }
    }
    /// Tools that paint on the canvas instead of manipulating bones.
    var isPaintTool: Bool { self == .draw || self == .weight || self == .scatter || self == .points }
}

enum PointMode: String, CaseIterable, Identifiable {
    case move, insert, delete
    var id: String { rawValue }
    var title: String {
        switch self {
        case .move: return "拖动"
        case .insert: return "插点"
        case .delete: return "删点"
        }
    }
}

enum Panel: String, CaseIterable, Identifiable {
    case ai, layers, bones, props, timeline, export
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .ai: return "sparkles"
        case .layers: return "square.3.layers.3d"
        case .bones: return "bone"
        case .props: return "slider.horizontal.3"
        case .timeline: return "rectangle.split.1x2"
        case .export: return "square.and.arrow.up"
        }
    }
    var title: String {
        switch self {
        case .ai: return "AI"
        case .layers: return "图层"
        case .bones: return "骨骼"
        case .props: return "属性"
        case .timeline: return "时间轴"
        case .export: return "导出"
        }
    }
}

enum PlannerKind: String, CaseIterable, Identifiable {
    case onDevice, cloud, builtin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .onDevice: return "端侧模型"
        case .cloud: return "云端模型"
        case .builtin: return "内置指令"
        }
    }
}

enum BoneProperty: String, CaseIterable, Identifiable {
    case rotation, x, y, scaleX, scaleY
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rotation: return "旋转 °"
        case .x: return "X"
        case .y: return "Y"
        case .scaleX: return "缩放 X"
        case .scaleY: return "缩放 Y"
        }
    }
    var range: ClosedRange<Double> {
        switch self {
        case .rotation: return -180...180
        case .x, .y: return -800...800
        case .scaleX, .scaleY: return 0.1...3
        }
    }
}

extension BoneAnimation {
    subscript(_ key: BoneProperty) -> Track {
        get {
            switch key {
            case .rotation: return rotation
            case .x: return x
            case .y: return y
            case .scaleX: return scaleX
            case .scaleY: return scaleY
            }
        }
        set {
            switch key {
            case .rotation: rotation = newValue
            case .x: x = newValue
            case .y: y = newValue
            case .scaleX: scaleX = newValue
            case .scaleY: scaleY = newValue
            }
        }
    }
}

enum LayerProperty: String, CaseIterable, Identifiable {
    case x, y, rotation, scaleX, scaleY, opacity
    var id: String { rawValue }
    var title: String {
        switch self {
        case .x: return "X"
        case .y: return "Y"
        case .rotation: return "旋转 °"
        case .scaleX: return "缩放 X"
        case .scaleY: return "缩放 Y"
        case .opacity: return "不透明度"
        }
    }
}

extension LayerAnimation {
    subscript(_ key: LayerProperty) -> Track {
        get {
            switch key {
            case .x: return x
            case .y: return y
            case .rotation: return rotation
            case .scaleX: return scaleX
            case .scaleY: return scaleY
            case .opacity: return opacity
            }
        }
        set {
            switch key {
            case .x: x = newValue
            case .y: y = newValue
            case .rotation: rotation = newValue
            case .scaleX: scaleX = newValue
            case .scaleY: scaleY = newValue
            case .opacity: opacity = newValue
            }
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var project: Project
    @Published var currentTime: Double = 0
    @Published var isPlaying = false
    @Published var selection: Selection = .none
    @Published var tool: Tool = .rotate
    @Published var viewZoom: Double = 1
    @Published var viewCenter: Vec2?
    @Published var revision: Int = 0
    @Published var showBones = true
    @Published var onionSkin = false
    // Brush / weight / scatter / point-editing state
    @Published var brushColor: String = "#FF9F0A"
    @Published var brushWidth: Double = 12
    @Published var brushFill = false
    @Published var brushSmooth = true
    @Published var brushAppend = false
    @Published var strokePoints: [Vec2] = []
    @Published var weightBoneID: UUID?
    @Published var weightRadius: Double = 70
    @Published var weightAdd = true
    @Published var scatterSprite: String = "star"
    @Published var scatterRadius: Double = 44
    @Published var scatterSize: Double = 80
    @Published var scatterColor: String = "#FFD60A"
    @Published var pointMode: PointMode = .move
    @Published var selectedPoint: PointRef?
    @Published var selectedMarker: UUID?
    @Published var cloudAvailable = false
    @Published var baking = false
    // Undo / clipboard
    @Published var history = History()
    var clipboard = Clipboard()
    // Timeline multi-select (rowID + "/" + keyID)
    @Published var selectedKeys: Set<String> = []
    // Onion skin
    @Published var onionFrames = 2
    @Published var onionOpacity: Double = 0.3
    @Published var onionShowBones = false
    // Canvas rotation (two-finger rotate)
    @Published var viewRotation: Double = 0
    // Weight heat map
    @Published var weightHeatMap = true
    // iCloud auto sync
    var autoSyncCloud: Bool {
        get { UserDefaults.standard.bool(forKey: "cloud.autoSync") }
        set { UserDefaults.standard.set(newValue, forKey: "cloud.autoSync") }
    }
    @Published var panel: Panel = .ai
    @Published var panelHeight: Double = 300
    @Published var toast: String?
    @Published var toastIsError = false
    // Chat-first UI
    @Published var chatMessages: [ChatMessage] = []
    @Published var chatBusy = false
    @Published var chatDraft = ""
    @Published var suggestions: [String] = ChatPlanner.initialSuggestions
    @Published var showReplyCard = false
    @Published var showAdvanced = false
    @Published var showChatSettings = false
    var wasPlayingBeforeSettings = false
    /// Set when something has to open right after the Settings sheet has gone.
    var pendingAfterSettings = ""
    @Published var showOnboarding = false
    @Published var showDiagLog = false
    /// Bumped when a request starts; the chat view drops the keyboard so the result is visible.
    @Published var keyboardDismissRequest = 0
    var onboardingSeen: Bool {
        get { UserDefaults.standard.bool(forKey: "onboarding.seen") }
        set { UserDefaults.standard.set(newValue, forKey: "onboarding.seen") }
    }
    @Published var showChatLog = false
    @Published var showChatProjects = false
    /// image | psd | video | audio | sequence – non-empty makes ChatView present the matching picker.
    @Published var chatImportKind = ""
    /// Speech requested by the chat; rendered one after another so several lines queue up in the clip.
    var speechQueue: [(text: String, at: Double, style: String)] = []
    var lastPlanStart = 0.0
    var lastPlanEnd = 0.0
    var lastPlan = PlanSpec()
    @Published var lastReport: ApplyReport?
    @Published var plannerKind: PlannerKind = .onDevice
    @Published var cloudProvider: CloudProvider
    @Published var detectedModels: [String] = []
    @Published var cloudStatus = ""
    @Published var detecting = false
    /// Model chosen by auto-detection for the request in flight (empty = use the saved model name).
    var resolvedCloudModel = ""
    @Published var cloudBaseURL: String
    @Published var cloudModel: String
    @Published var cloudAPIKey: String
    @Published var isPlanning = false
    @Published var exportProgress: Double?
    @Published var exportResult: URL?
    @Published var exportMessage: String?
    @Published var documentName: String
    @Published var docID: String?
    @Published var isRecording = false
    @Published var canvasSize: CGSize = .zero
    @Published var inputActive = false

    let renderer = Renderer.make()
    var recorder: AudioRecorder?
    var strokeForces: [Double] = []
    var forceAtStart: Double = 1
    var audioPlayer: AVAudioPlayer?
    @Published var waveform: [Float]?
    /// `-preview wave|jump|dance|talk|all` launch argument: auto-builds a clip and plays (used by CI screenshots).
    let previewScenario: String? = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "-preview"), i + 1 < a.count { return a[i + 1] }
        return nil
    }()
    var exportTask: Task<Void, Never>?
    private var displayLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var autosaveWork: DispatchWorkItem?
    private var toastTask: Task<Void, Never>?

    struct DragState {
        var kind: DragKind
        var boneID: UUID?
        var startWorld: Vec2
        var startState: ViewState
        var startCenter: Vec2
        var accum: Double
        var lastRaw: Double
        var baseRot: Double
        var baseX: Double
        var baseY: Double
        var parentAngle: Double
        var restAngle: Double
    }
    enum DragKind { case rotate, ik, move, pan }
    var drag: DragState?

    struct ViewState {
        var scale: Double
        var center: Vec2
        var size: CGSize
        var rotation: Double = 0
        /// Screen → world: unrotate around the screen centre, unscale, translate.
        func world(fromScreen p: Vec2) -> Vec2 {
            let q = p - Vec2(size.width / 2, size.height / 2)
            let c = cos(-rotation), s = sin(-rotation)
            let r = Vec2(q.x * c - q.y * s, q.x * s + q.y * c) / scale
            return r + center
        }
        func screen(fromWorld w: Vec2) -> Vec2 {
            let d = (w - center) * scale
            let c = cos(rotation), s = sin(rotation)
            let r = Vec2(d.x * c - d.y * s, d.x * s + d.y * c)
            return r + Vec2(size.width / 2, size.height / 2)
        }
    }

    /// nil → restore the last document (or the demo); a doc ID → open that document (new window).
    var openDocID: String?

    init(openDocID: String? = nil) {
        self.openDocID = openDocID
        let defaults = UserDefaults.standard
        project = Project()
        documentName = ""
        cloudBaseURL = defaults.string(forKey: "cloud.baseURL") ?? "https://open.bigmodel.cn/api/coding/paas/v4"
        cloudModel = defaults.string(forKey: "cloud.model") ?? "glm-5.3-flash"
        cloudProvider = CloudProvider(rawValue: defaults.string(forKey: "cloud.provider") ?? "") ?? .auto
        detectedModels = defaults.stringArray(forKey: "cloud.models") ?? []
        cloudAPIKey = Keychain.load(key: "cloud.apiKey") ?? ""
        plannerKind = PlannerKind(rawValue: defaults.string(forKey: "planner.kind") ?? "") ?? .onDevice
        tool = Tool(rawValue: defaults.string(forKey: "tool") ?? "") ?? .rotate
        renderer?.viewModel = self
        MaskProvider.install()
        if ZipReader.deflateDecoder == nil {
            ZipReader.deflateDecoder = { data in
                let out = try? (data as NSData).decompressed(using: .zlib)
                return out as Data?
            }
        }
        if plannerKind == .onDevice, !OnDevicePlannerSupport.available { plannerKind = .cloud }
        if plannerKind == .cloud, cloudAPIKey.isEmpty { plannerKind = .builtin }
        bootstrapDocument()
    }

    // MARK: - View transform

    var canvasCenter: Vec2 { Vec2(project.canvasWidth / 2, project.canvasHeight / 2) }

    func viewState(pose: Pose, size: CGSize) -> ViewState {
        let fit = min(Double(size.width) / project.canvasWidth, Double(size.height) / project.canvasHeight) * 0.9
        let scale = max(0.01, fit * viewZoom * pose.camera.zoom)
        let center = viewCenter ?? pose.camera.center
        return ViewState(scale: scale, center: center, size: size, rotation: viewRotation)
    }

    func viewTransform(pose: Pose, pixelWidth: Double, pixelHeight: Double) -> Renderer.ViewTransform {
        let fit = min(pixelWidth / project.canvasWidth, pixelHeight / project.canvasHeight) * 0.9
        let scale = max(0.01, fit * viewZoom * pose.camera.zoom)
        let center = viewCenter ?? pose.camera.center
        return Renderer.ViewTransform(scale: scale, center: center, width: pixelWidth, height: pixelHeight, rotation: viewRotation)
    }

    private var poseCache: (key: Int, time: Double, pose: Pose)?
    /// Pose is evaluated by every panel and the overlay each frame; cache it per (revision, time).
    var pose: Pose {
        let key = revision &+ project.layers.count &* 31 &+ project.bones.count &* 101
        if let c = poseCache, c.key == key, c.time == currentTime { return c.pose }
        let p = Pose(project: project, time: currentTime)
        poseCache = (key, currentTime, p)
        return p
    }

    func fitView() {
        viewCenter = nil
        viewZoom = 1
        viewRotation = 0
    }

    func pinch(base: Double, factor: Double, anchor: Vec2, size: CGSize) {
        viewZoom = base
        zoom(by: factor, anchorScreen: anchor, size: size)
    }

    func zoom(by factor: Double, anchorScreen: Vec2, size: CGSize) {
        let st = viewState(pose: pose, size: size)
        let world = st.world(fromScreen: anchorScreen)
        let newZoom = max(0.15, min(10, viewZoom * factor))
        let newScale = st.scale * (newZoom / viewZoom)
        viewZoom = newZoom
        // Undo the canvas rotation when converting the screen offset into world space.
        let off = anchorScreen - Vec2(size.width / 2, size.height / 2)
        let c = cos(-viewRotation), s = sin(-viewRotation)
        viewCenter = world - Vec2(off.x * c - off.y * s, off.x * s + off.y * c) / newScale
    }

    // MARK: - Playback

    func togglePlay() { if isPlaying { pause() } else { play() } }
    func play() {
        guard !isPlaying else { return }
        if currentTime >= project.duration - 0.001 { currentTime = 0 }
        isPlaying = true
        lastTick = 0
        attachAudioPlayer()
        startAudioPlayback()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }
    func pause() {
        isPlaying = false
        displayLink?.invalidate()
        displayLink = nil
        stopAudioPlayback()
    }
    @objc private func tick(_ link: CADisplayLink) {
        guard project.duration > 0 else { pause(); return }
        if lastTick == 0 { lastTick = link.timestamp; return }
        let dt = min(0.1, link.timestamp - lastTick)
        lastTick = link.timestamp
        var t = currentTime + dt
        if t >= project.duration {
            if project.loop { t = t.truncatingRemainder(dividingBy: project.duration); startAudioPlayback() } else { t = project.duration; pause() }
        }
        currentTime = t
    }
    func scrub(to t: Double) { currentTime = max(0, min(project.duration, t)) }
    func stepFrames(_ n: Int) {
        let f = 1.0 / Double(max(1, project.fps))
        scrub(to: ((currentTime / f).rounded() + Double(n)) * f)
    }
    var frameLabel: String {
        let f = Int((currentTime * Double(project.fps)).rounded())
        return String(format: "%.2fs  f%d", currentTime, f)
    }

    // MARK: - Mutation / persistence

    func mutate(label: String = "编辑", _ edit: (inout Project) -> Void) {
        history.record(current: project, time: currentTime, label: label)
        edit(&project)
        selectedKeys = selectedKeys.filter { ref in
            // Drop selections whose key no longer exists.
            let parts = ref.split(separator: "/").map(String.init)
            guard parts.count == 2, let kid = UUID(uuidString: parts[1]) else { return false }
            return project.bones.contains { $0.anim.rotation.keys.contains { $0.id == kid } } || project.layers.contains { l in
                l.anim.switchIndex.keys.contains { $0.id == kid } || l.anim.opacity.keys.contains { $0.id == kid } || l.anim.x.keys.contains { $0.id == kid } || l.anim.y.keys.contains { $0.id == kid } || l.anim.rotation.keys.contains { $0.id == kid }
            }
        }
        changed()
    }

    // MARK: - Undo / redo

    func undo() {
        guard let (p, t) = history.undo(current: project, time: currentTime) else { return }
        project = p
        currentTime = min(t, p.duration)
        selection = .none
        selectedKeys = []
        changed()
        showToast("撤销：\(history.redoLabel ?? "")")
    }

    func redo() {
        guard let (p, t) = history.redo(current: project, time: currentTime) else { return }
        project = p
        currentTime = min(t, p.duration)
        selection = .none
        selectedKeys = []
        changed()
        showToast("重做：\(history.undoLabel ?? "")")
    }

    // MARK: - Copy / paste / duplicate / mirror

    func copySelected(includeBones: Bool = true) {
        switch selection {
        case .layer(let id):
            clipboard = Clipboard.copyLayer(id, from: project, includeBones: includeBones)
            showToast("已复制图层" + (includeBones ? "（含骨骼）" : ""))
        case .bone(let id):
            clipboard = Clipboard.copyBones(id, from: project)
            showToast("已复制骨骼链")
        case .none:
            showToast("先选中一个图层或骨骼", error: true)
        }
    }

    func paste(offset: Vec2 = Vec2(40, 40)) {
        guard !(clipboard.layers.isEmpty && clipboard.bones.isEmpty) else { showToast("剪贴板是空的", error: true); return }
        history.record(current: project, time: currentTime, label: "粘贴")
        let ids = Clipboard.paste(clipboard, into: &project, layerOffset: offset, boneOffset: Vec2(0, 40))
        guard !ids.isEmpty else { return }
        if let l = project.layer(ids.first ?? UUID()) { selection = .layer(l.id) }
        changed()
        showToast("已粘贴 \(ids.count) 个图层")
    }

    func duplicateSelected() {
        copySelected(includeBones: true)
        paste()
        showToast("已创建副本")
    }

    func flipSelected() {
        guard case .layer(let id) = selection else { showToast("先选中一个图层", error: true); return }
        mutate(label: "水平翻转") { Mirror.flipLayer(id, in: &$0) }
        showToast("已水平翻转")
    }

    func swapPoseSides() {
        mutate(label: "左右交换姿势") { _ = Mirror.swapPose(project: &$0, at: currentTime) }
        showToast("已把左侧姿势镜像到右侧")
    }

    // MARK: - Weight tools / cutout

    func smoothWeights(passes: Int = 1) {
        guard case .layer(let id) = selection else { return }
        mutate(label: "平滑权重") { WeightTools.smooth(project: &$0, layerID: id, passes: passes) }
        showToast("已平滑权重")
    }

    func mirrorWeights() {
        guard case .layer(let id) = selection else { return }
        mutate(label: "镜像权重") { _ = WeightTools.mirror(project: &$0, layerID: id) }
        showToast("已左右镜像权重")
    }

    func resetWeightsAll() {
        guard case .layer(let id) = selection else { return }
        mutate(label: "重置权重") { if let i = $0.layerIndex(id) { $0.layers[i].weightOverrides = nil } }
    }

    /// Removes the background of the selected image layer using the same Vision mask as auto-rig.
    func cutoutSelected() {
        guard case .layer(let id) = selection, let l = project.layer(id), l.kind == .image,
              let aid = l.assetID, let asset = project.assets.first(where: { $0.id == aid }),
              let image = VectorRasterizer.image(fromBase64: asset.pngBase64) else { showToast("先选中一个图像图层", error: true); return }
        let masks = MaskProvider.instanceMasks(image)
        guard let mask = masks.first, let (cg, rect) = MaskProvider.croppedInstance(image, mask: mask) else { showToast("没有识别到主体", error: true); return }
        guard let png = Exporter.pngData(cg) else { return }
        let fw = Double(image.width), fh = Double(image.height)
        let scale = min(l.bounds.width / fw, l.bounds.height / fh)
        let ox = l.bounds.center.x - fw * scale / 2, oy = l.bounds.center.y - fh * scale / 2
        let b = Rect(minX: ox + rect.minX * scale, minY: oy + (fh - rect.maxY) * scale, maxX: ox + rect.maxX * scale, maxY: oy + (fh - rect.minY) * scale)
        mutate(label: "去背景") { p in
            guard let i = p.layerIndex(id) else { return }
            if let ai = p.assets.firstIndex(where: { $0.id == aid }) { p.assets[ai].pngBase64 = png.base64EncodedString() }
            p.layers[i].bounds = b
            p.layers[i].pivot = b.center
            p.layers[i].weightOverrides = nil
        }
        showToast("已去掉背景")
    }
    func changed() {
        revision += 1
        if currentTime > project.duration { currentTime = project.duration }
        renderer?.prewarm(project: project)
        scheduleAutosave()
    }
    private func scheduleAutosave() {
        autosaveWork?.cancel()
        let p = project
        let id = docID
        let work = DispatchWorkItem {
            DispatchQueue.global(qos: .utility).async {
                ProjectStore.saveAutosave(p)
                if let id { try? ProjectStore.saveDoc(id: id, project: p) }
            }
        }
        autosaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    func showToast(_ text: String, error: Bool = false) {
        toast = text
        toastIsError = error
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: - Selection

    var selectedBone: Bone? { project.bone(selection.boneID) }
    var selectedLayer: Layer? { project.layer(selection.layerID) }

    func selectBone(_ id: UUID?) { selection = id.map { .bone($0) } ?? .none }
    func selectLayer(_ id: UUID?) { selection = id.map { .layer($0) } ?? .none }

    // MARK: - Property editing (always writes a keyframe at the playhead)

    func setBoneValue(_ id: UUID, _ key: BoneProperty, _ value: Double) {
        mutate(label: key == .rotation ? "旋转骨骼" : "骨骼属性") { p in
            guard let i = p.boneIndex(id) else { return }
            p.bones[i].anim[key].setKey(time: currentTime, value: value)
        }
    }
    func setLayerValue(_ id: UUID, _ key: LayerProperty, _ value: Double) {
        mutate(label: "图层属性") { p in
            guard let i = p.layerIndex(id) else { return }
            p.layers[i].anim[key].setKey(time: currentTime, value: value)
        }
    }
    func setSwitchIndex(_ layerID: UUID, _ index: Int) {
        mutate(label: "切换子图层") { p in
            guard let i = p.layerIndex(layerID) else { return }
            p.layers[i].anim.switchIndex.setKey(time: currentTime, value: Double(index), easing: .linear)
        }
    }
    func removeKey(_ key: BoneProperty, _ id: UUID) {
        mutate { p in guard let i = p.boneIndex(id) else { return }; p.bones[i].anim[key].remove(id: id) }
    }
    func setKeyEasing(_ key: BoneProperty, bone: UUID, keyID: UUID, easing: Easing) {
        mutate { p in guard let i = p.boneIndex(bone) else { return }; p.bones[i].anim[key].update(id: keyID, easing: easing) }
    }
    func clearAnimation() {
        mutate { p in ActionApplier.clearAnimation(&p) }
        showToast("已清空动画")
    }
}
