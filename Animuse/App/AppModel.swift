import SwiftUI
import Combine
import UIKit
import MetalKit
import QuartzCore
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

@MainActor
final class AppModel: ObservableObject {
    private var synchronizingLiveRigs = false
    @Published var project: Project {
        didSet {
            // Also invalidate edits made before an undo transaction increments revision.
            poseCache = nil
            renderer?.projectDidChange()
            syncPlaybackClock()
            if filmAgent.hasDrawingHold { filmConfigurationID = UUID() }
            if filmDubbingHold != nil { filmDubbingHold = nil }
            guard !synchronizingLiveRigs else { return }
            let linkedRigs = !project.liveRigReferences.isEmpty
            let pointColorChanged = oldValue.layers != project.layers &&
                project.layers.contains { $0.art?.hasPointColors == true }
            let movingSheets = project.layers.contains { $0.planeTravel != nil }
            guard linkedRigs || pointColorChanged || movingSheets else { return }
            synchronizingLiveRigs = true
            defer { synchronizingLiveRigs = false }
            var resolved = project
            do {
                if pointColorChanged { try PointColors.validate(resolved,changedFrom:oldValue) }
                if linkedRigs { try resolved.refreshRigReferences(previous:oldValue) }
                if movingSheets { try PlaneTravelEdit.validate(in:resolved) }
                if resolved != project { project = resolved }
            } catch {
                // Keep edits atomic in the active document. On a newly opened
                // document, never restore another document's contents over it;
                // the persisted materialized reference remains visible.
                let prior = Set(oldValue.liveRigReferences.map(\.id))
                let current = Set(project.liveRigReferences.map(\.id))
                if !prior.isDisjoint(with:current) || pointColorChanged || movingSheets { project = oldValue }
                showToast(error.localizedDescription,error:true)
            }
        }
    }
    /// Views re-read the clock through `objectWillChange`. Scrubs and seeks
    /// announce every change; playback announces once per project frame
    /// (see `advanceClock`).
    private var clockTime: Double = 0
    var currentTime: Double {
        get { clockTime }
        set { clockTime = newValue; clockAnnouncement &+= 1 }
    }
    @Published private var clockAnnouncement = 0
    @Published var isPlaying = false
    @Published var selection: Selection = .none
    @Published var tool: Tool = .rotate
    @Published var viewZoom: Double = 1 {
        didSet { if viewZoom != oldValue { renderer?.previewFrames.clear() } }
    }
    @Published var mergedTimeline = false
    var zeroReturn:(epoch:UUID,time:Double)?
    @Published var viewCenter: Vec2? {
        didSet { if viewCenter != oldValue { renderer?.previewFrames.clear() } }
    }
    @Published var revision: Int = 0
    @Published var showBones = true
    @Published var onionSkin = false {
        didSet { if onionSkin != oldValue { renderer?.previewFrames.clear() } }
    }
    // Brush / weight / scatter / point-editing state
    @Published var brushColor: String = "#FF9F0A"
    @Published var brushWidth: Double = 12
    @Published var useVectorBrush = false
    @Published var vectorBrush = VectorBrush.Recipe()
    @Published var brushOnSelection = false
    var vectorTouch: VectorBrush.Touch?
    @Published var brushFill = false
    @Published var brushSmooth = true
    @Published var brushAppend = false
    @Published var drawingGuide: DrawingGuide = .freehand
    @Published var canvasSnap: CanvasSnap.Preset = CanvasSnap.Preset(rawValue: UserDefaults.standard.string(forKey:"canvasSnapPreset") ?? "") ?? .off {
        didSet { UserDefaults.standard.set(canvasSnap.rawValue, forKey:"canvasSnapPreset") }
    }
    var activeCanvasSnap: CanvasSnap.Preset = .off
    @Published var pointSnapAxis: CanvasSnap.Axis = .xy
    @Published var pointSnapDrag: CanvasSnap.PointDrag?
    var canvasSnapForStage: CanvasSnap.Preset {
        if tool == .points && pointMode == .move { return canvasSnap }
        return project.camera.multiplane?.enabled == true ? .off : canvasSnap
    }
    var usePointGuide: Bool {
        tool == .points && pointMode == .move && (inputActive ? activeCanvasSnap : canvasSnapForStage) != .off
    }
    var activeDrawingGuide: DrawingGuide = .freehand
    @Published var strokePoints: [Vec2] = []
    @Published var weightBoneID: UUID?
    @Published var weightRadius: Double = 70
    @Published var weightAdd = true
    @Published var scatterSprite: String = "star"
    @Published var scatterRadius: Double = 44
    @Published var scatterSize: Double = 80
    @Published var scatterColor: String = "#FFD60A"
    @Published var pointMode: PointMode = .move
    @Published var correctPointPoseLayer: UUID?
    @Published var selectedPoint: PointRef?
    var pointGrabOffset = Vec2.zero
    @Published var selectedMarker: UUID?
    @Published var cloudAvailable = false
    @Published var baking = false
    // Undo / clipboard
    @Published var history = History()
    var clipboard = Clipboard()
    // Explicit in-app branch shelf. The system pasteboard is never consulted.
    @Published var branchClipboard: LayerTransfer?
    // Keys are only unique within a track: pasted skeletons can reuse key IDs.
    @Published var trackBrowser: TimelineFinder.Window?
    @Published var selectedKeys: Set<TimelineKey> = []
    // Onion skin
    @Published var onionFrames = 2
    @Published var onionOpacity: Double = 0.3
    @Published var onionShowBones = false
    @Published var traceSettings = TraceSettings()
    var traceLog = StudioTrace.Log()
    // Canvas rotation (two-finger rotate)
    @Published var viewRotation: Double = 0 {
        didSet { if viewRotation != oldValue { renderer?.previewFrames.clear() } }
    }
    // Weight heat map
    @Published var weightHeatMap = true
    // iCloud auto sync
    var autoSyncCloud: Bool {
        get { UserDefaults.standard.bool(forKey: "cloud.autoSync") }
        set { UserDefaults.standard.set(newValue, forKey: "cloud.autoSync") }
    }
    @Published var panel: Panel = .ai
    @Published var panelHeight: Double = 300
    let deskStore = EditorDesk.Store()
    @Published var deskBook = EditorDesk.Book()
    @Published var deskLayout = EditorDesk.Layout()
    @Published var deskOpen = false
    @Published var toast: String?
    @Published var toastIsError = false
    // Chat-first UI
    @Published var chatBook = ChatTaskBook() {
        didSet {
            if chatBook.activeID != oldValue.activeID {
                filmDubbingHold=nil
                #if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
                portraitComparison=nil
                #endif
            }
        }
    }
    var chatTaskStore = ChatTaskStore()
    var savedChatBook: ChatTaskBook?
    var restoringChatTask = false
    var chatTaskDirty = false
    @Published var chatBookUnavailable = false
    var windowChatBooks: [String:(book:ChatTaskBook, original:ChatTaskBook?)] = [:]
    var chatTaskReview: (id:UUID,destination:ChatTaskDestination)?
    var chatTaskSaveWork: DispatchWorkItem?
    var chatTaskPlans: [UUID:(revision:Int,plan:PlanSpec)] = [:]
    var chatCloudScope = UUID()
    @Published var chatMessages: [ChatMessage] = [] {
        didSet { chatTaskDidChange() }
    }
    @Published var chatBusy = false {
        didSet { if oldValue && !chatBusy { flushChatTask() } }
    }
    #if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
    @Published var artStudioGallery: ArtStudio.Gallery?
    @Published var portraitComparison: ArtStudio.PortraitComparison?
    @Published var freeSVGDownload: FreeSVGStudio.Download?
    #endif
    @Published var artStudioStatus: String?
    @Published var artStudioPreview: Data?
    @Published var filmAgent = FilmAgentState()
    @Published var filmDubbingHold: FilmDubbingHold?
    var filmAgentTask: Task<Void,Never>?
    var filmAgentExportID: UUID?
    @Published var chatDirector: DirectorRequest?
    @Published var editorDirector: DirectorRequest?
    @Published var pendingStudioReview: StudioReview?
    @Published var pendingStudioHandoff: StudioHandoff?
    @Published var chatDraft = "" {
        didSet {
            if oldValue != chatDraft { chatTaskDidChange() }
            // The continue button reserves chatBusy before it clears the field.
            // A user edit (even edit → revert) must not revive an old approval.
            if !chatBusy && oldValue != chatDraft {
                if filmAgent.hasDrawingHold { filmAgent = FilmAgentState() }
                filmDubbingHold = nil
            }
        }
    }
    @Published var suggestions: [String] = ChatPlanner.initialSuggestions
    @Published var showReplyCard = false
    // A contextual drawer shares the Metal canvas and composer. No separate editor window.
    @Published var showsToolDrawer = false
    /// Compatibility for desk commands, review presenters and old test launch routes.
    var showAdvanced: Bool {
        get { showsToolDrawer }
        set { showsToolDrawer = newValue }
    }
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
    @Published var speechTask: Task<Void, Never>?
    var speechTicket = UUID()
    var lastPlanStart = 0.0
    var lastPlanEnd = 0.0
    var lastPlan = PlanSpec()
    var lastStudioReceipt: StudioReceipt?
    var lastPictureResult: StudioPictureQC.Receipt?
    var pictureRunID: UUID?
    @Published var lastReport: ApplyReport?
    // Invalidate a pending continuation without retaining any credential or URL.
    private(set) var filmConfigurationID = UUID() {
        didSet { if filmConfigurationID != oldValue { filmDubbingHold = nil } }
    }
    @Published var plannerKind: PlannerKind = .onDevice {
        didSet { if oldValue != plannerKind { filmConfigurationID = UUID() } }
    }
    @Published var cloudProvider: CloudProvider {
        didSet { if oldValue != cloudProvider { chatCloudScope = UUID(); filmConfigurationID = UUID(); invalidateCloudModels() } }
    }
    @Published var cloudServices: [CloudServiceProfile] = []
    @Published var activeCloudServiceID = CloudServiceProfile.legacy
    @Published var cloudReasoning = CloudReasoning.standard {
        didSet { if oldValue != cloudReasoning { invalidateCloudConfiguration() } }
    }
    @Published var cloudModelLimits: [String:Int] = [:] {
        didSet { if oldValue != cloudModelLimits { invalidateCloudConfiguration() } }
    }
    var cloudModelInfo: [String:CloudWire.ModelInfo] = [:]
    func invalidateCloudConfiguration() { filmConfigurationID = UUID() }
    @Published var detectedModels: [String] = [] {
        didSet {
            if cloudModel.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
               CloudWire.pickModel(oldValue) != CloudWire.pickModel(detectedModels) { filmConfigurationID = UUID() }
        }
    }
    @Published var cloudStatus = ""
    @Published var detecting = false
    var lastCloudProbeAt: TimeInterval?
    /// Model chosen by auto-detection for the request in flight (empty = use the saved model name).
    var resolvedCloudModel = ""
    @Published var cloudBaseURL: String {
        didSet { if oldValue != cloudBaseURL { chatCloudScope = UUID(); filmConfigurationID = UUID(); invalidateCloudModels() } }
    }
    @Published var cloudModel: String {
        didSet { if oldValue != cloudModel { filmConfigurationID = UUID(); resolvedCloudModel = "" } }
    }
    @Published var cloudAPIKey: String {
        didSet { if oldValue != cloudAPIKey { chatCloudScope = UUID(); filmConfigurationID = UUID(); invalidateCloudModels() } }
    }
    // Read live so another iPad window cannot retain a deleted/replaced credential.
    static let miMoSettingsDidChange = Notification.Name("Animuse.MiMoSettingsDidChange")
    private static var miMoSettingsToken = UUID()
    var miMoConfigurationVersion: UUID { Self.miMoSettingsToken }
    var miMoAPIKey: String { Keychain.load(key: "speech.mimo.apiKey") ?? "" }
    var miMoVoice: String {
        let voice = UserDefaults.standard.string(forKey: "speech.mimo.voice") ?? "冰糖"
        return MiMoTTS.voices.contains(voice) ? voice : "冰糖"
    }
    // Main-actor gate for concurrent submissions while voice synthesis is awaiting I/O.
    var filmInstallationInProgress = false

    @discardableResult
    func saveMiMoSettings(apiKey: String, voice: String) -> Bool {
        let value = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixCheck = value.lowercased()
        guard MiMoTTS.voices.contains(voice),
              !prefixCheck.hasPrefix("tp-"), !prefixCheck.hasPrefix("ttp-"),
              value.utf8.count <= 512,
              value.utf8.allSatisfy({ (33...126).contains($0) }) else { return false }
        if value != miMoAPIKey || value.isEmpty {
            guard Keychain.save(key: "speech.mimo.apiKey", value: value, deviceOnly: true) else { return false }
        }
        UserDefaults.standard.set(voice, forKey: "speech.mimo.voice")
        Self.miMoSettingsToken = UUID()
        filmDubbingHold = nil
        NotificationCenter.default.post(name: Self.miMoSettingsDidChange, object: nil)
        return true
    }
    @Published var isPlanning = false
    let renderQueue = BatchRenderQueue.native()
    @Published var exportProgress: Double? {
        didSet {
            guard let value = exportProgress, value.isFinite, filmAgent.isRunning,
                  filmAgentExportID == exportEpoch else { return }
            filmAgent.progress = max(filmAgent.progress ?? 0, 0.68 + 0.30 * max(0, min(1, value)))
            if value >= 1 { filmAgent.status = "封装视频与音轨" }
        }
    }
    @Published var exportResult: URL?
    @Published var fileDeskSession = StudioFileDesk.Session()
    @Published var exportMessage: String?
    @Published var documentName: String
    @Published var docID: String? {
        didSet {
            if docID != oldValue { unregisterDraftReferenceWindow() }
        }
    }
    var documentHandle: DocumentLibrary.Handle?
    // Lifetimes of asynchronous work are tied to the document that started it.
    var documentEpoch = UUID() {
        didSet {
            // Revoke immediately, including before SwiftUI's next onChange pass.
            if documentEpoch != oldValue {
                #if os(iOS) && !ANIMUSE_CONTROLLER_HOST && !ANIMUSE_FILM_HOST
                portraitComparison=nil
                #endif
                renderer?.previewFrames.clear()
                unregisterDraftReferenceWindow()
                filmDubbingHold = nil
            }
            // Do not present the previous film's output as this project's result.
            if !filmAgent.isRunning { filmAgent = FilmAgentState() }
        }
    }
    @Published var watchedMedium: PortableMedia.Target?
    @Published var watchedMediaTargets: Set<PortableMedia.Target> = []
    var mediaWatchTask: Task<Void, Never>?
    var documentSavePending = false
    var audioRequestID = UUID()
    var exportEpoch = UUID()
    @Published var isRecording = false
    @Published var canvasSize: CGSize = .zero
    @Published var inputActive = false

    let renderer = Renderer.make()
    var recorder: AudioRecorder?
    var strokeForces: [Double] = []
    var forceAtStart: Double = 1
    var audioPlayer: AVAudioPlayer?
    @Published var waveform: [Float]?
    var waveformAudio: AudioTrack?
    var waveformTask: Task<Void, Never>?
    /// `-preview wave|jump|dance|talk|all` launch argument: auto-builds a clip and plays (used by CI screenshots).
    let previewScenario: String? = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "-preview"), i + 1 < a.count { return a[i + 1] }
        return nil
    }()
    var exportTask: Task<Void, Never>?
    private var displayLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    var autosaveWork: DispatchWorkItem?
    let savedReferenceWatcher = SavedReferenceWatcher()
    let liveReferenceWindowID = UUID()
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
            let q = p - Vec2(Double(size.width) / 2, Double(size.height) / 2)
            let c = cos(-rotation), s = sin(-rotation)
            let r = Vec2(q.x * c - q.y * s, q.x * s + q.y * c) / scale
            return r + center
        }
        func screen(fromWorld w: Vec2) -> Vec2 {
            let d = (w - center) * scale
            let c = cos(rotation), s = sin(rotation)
            let r = Vec2(d.x * c - d.y * s, d.x * s + d.y * c)
            return r + Vec2(Double(size.width) / 2, Double(size.height) / 2)
        }
    }

    /// nil → restore the last document (or the demo); a doc ID → open that document (new window).
    var openDocID: String?

    init(openDocID: String? = nil) {
        self.openDocID = openDocID
        let defaults = UserDefaults.standard
        project = Project()
        documentName = ""
        let profiles = CloudServiceProfile.read(defaults)
        let active = profiles.first(where:{ $0.id == defaults.string(forKey:CloudServiceProfile.selectionKey) }) ?? profiles[0]
        cloudServices = profiles
        activeCloudServiceID = active.id
        cloudBaseURL = active.address
        cloudModel = active.model
        cloudProvider = active.provider
        detectedModels = active.models
        cloudAPIKey = Keychain.load(key:active.credentialKey) ?? ""
        cloudReasoning = active.reasoning
        cloudModelInfo = active.modelInfo
        cloudModelLimits = active.modelLimits
        chatCloudScope = active.scope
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
        if plannerKind == .onDevice, !OnDevicePlannerSupport.available { plannerKind = .builtin }
        bootstrapDocument()
        loadDesk(restoreLayout:true)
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
    // Only the playing canvas and its bone overlay use frame-locked time.
    // Editing, export, audio and the display link retain the original clock.
    var previewFrame: PreviewFrameSample? {
        guard isPlaying, !onionSkin, (renderer?.previewFrames.limit ?? 0) > 0 else { return nil }
        return PreviewFrameSample(clock:project.frameClock, duration:project.duration, time:currentTime)
    }
    var canvasPose: Pose { pose(at:previewFrame?.time ?? currentTime) }
    var pose: Pose { pose(at:currentTime) }

    private func pose(at time: Double) -> Pose {
        let key = revision &+ project.layers.count &* 31 &+ project.bones.count &* 101
        if let c = poseCache, c.key == key, c.time == time { return c.pose }
        let p = Pose(project: project, time: time)
        poseCache = (key, time, p)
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
        currentTime = PlaybackClock.start(from:currentTime,duration:project.duration,area:project.previewTimes)
        isPlaying = true
        lastTick = 0
        attachAudioPlayer()
        startAudioPlayback()
        syncPlaybackClock()
    }
    func pause() {
        isPlaying = false
        displayLink?.invalidate()
        displayLink = nil
        stopAudioPlayback()
    }
    /// The display link exists only while time can change something the user
    /// sees or hears. An empty document keeps the "playing" state, but
    /// announcing a clock that moves nothing to the whole interface on every
    /// refresh would cost a core for nothing.
    private var playbackHasContent: Bool {
        !project.layers.isEmpty || !project.bones.isEmpty || !project.linkedSceneList.isEmpty
            || !project.actionList.isEmpty || !project.actionInstanceList.isEmpty
            || project.audio != nil || project.audioArrangement != nil
            || project.voiceCues?.isEmpty == false || project.microphoneDial != nil || project.controllerDial != nil
    }
    private func syncPlaybackClock() {
        guard isPlaying else { return }
        if playbackHasContent {
            guard displayLink == nil else { return }
            lastTick = 0
            let target = PlaybackDisplayTarget(model: self)
            let link = CADisplayLink(target: target, selector: #selector(PlaybackDisplayTarget.pulse(_:)))
            // A scheduling hint, never a playback clock. Lower-refresh devices,
            // power saving and thermal limits may deliver fewer callbacks; tick(_:)
            // keeps using elapsed time instead of counting display refreshes.
            if project.frameRate > 60 {
                link.preferredFrameRateRange = CAFrameRateRange(minimum:30, maximum:120, preferred:120)
            }
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else if displayLink != nil {
            displayLink?.invalidate()
            displayLink = nil
        }
    }
    fileprivate func tick(_ link: CADisplayLink) {
        if lastTick == 0 { lastTick = link.timestamp; return }
        let step = PlaybackClock.advance(
            from: currentTime, by: link.timestamp - lastTick, duration: project.duration, loop: project.loop,
            area: project.previewTimes
        )
        lastTick = link.timestamp
        advanceClock(to: step.time)
        if step.stopped { pause() }
        else if step.wrapped { startAudioPlayback() }
    }
    /// The canvas shows whole project frames (PreviewFrameSample), so a
    /// refresh that lands in the frame already on screen has nothing new to
    /// show, while every announcement re-evaluates each view that observes
    /// this model. A 30 fps film on a 60 Hz display therefore announces the
    /// clock 30 times a second, not 60; the clock itself keeps the exact time.
    func advanceClock(to time: Double) {
        let clock = project.frameClock, duration = project.duration
        let frame = PreviewFrameSample(clock: clock, duration: duration, time: time)?.frame
        let shown = PreviewFrameSample(clock: clock, duration: duration, time: currentTime)?.frame
        let wrapped = time < currentTime
        clockTime = time
        if frame != shown || wrapped { clockAnnouncement &+= 1 }
    }
    /// True while playback advances the clock. Read by the native tests; the
    /// display link itself stays private.
    var playbackClockRunning: Bool { displayLink != nil }

    func scrub(to t: Double) {
        guard t.isFinite else { return }
        if isPlaying, let area = project.previewTimes, t < area.start || t >= area.end { pause() }
        currentTime = max(0, min(project.duration, t))
        if isPlaying { startAudioPlayback() }
    }

    func stepFrames(_ n: Int) {
        guard let count = project.frameClock.count(seconds:project.duration),
              let frame = Int(exactly:floor(currentTime * project.frameRate + 1e-7)) else { return }
        let start = min(count-1,max(0,frame))
        let (next,overflow) = start.addingReportingOverflow(n)
        guard !overflow else { return }
        pause()
        scrub(to:project.frameClock.seconds(min(count-1,max(0,next))))
    }
    var frameLabel: String {
        let count = project.frameClock.count(seconds:project.duration) ?? 1
        let f = min(count-1,max(0,Int(exactly:floor(currentTime * project.frameRate + 1e-7)) ?? 0))
        return String(format: "%.2fs  f%d", currentTime, f)
    }

    // MARK: - Mutation / persistence

    func mutate(label: String = "编辑", coalesce: Double = 0.6, _ edit: (inout Project) -> Void) {
        if project.liveRigReferences.isEmpty && !project.layers.contains(where:{ $0.art?.hasPointColors == true || $0.planeTravel != nil }) {
            history.record(current:project,time:currentTime,label:label,coalesce:coalesce)
            edit(&project)
        } else {
            let before = project, time = currentTime
            edit(&project)
            // project.didSet reconciles or rejects the full candidate. A
            // rejected private-child edit or source deletion is not an edit.
            guard project != before else { return }
            history.record(current:before,time:time,label:label,coalesce:coalesce)
        }
        if !selectedKeys.isEmpty { selectedKeys = TimelineEditing.validSelection(selectedKeys, in: project) }
        changed()
    }

    // MARK: - Undo / redo

    func undo() {
        guard let (p, t) = history.undo(current: project, time: currentTime) else { return }
        restoreHistoryProject(p, time: t)
        selection = .none
        selectedKeys = []
        changed()
        showToast("撤销：\(history.redoLabel ?? "")")
    }

    func redo() {
        guard let (p, t) = history.redo(current: project, time: currentTime) else { return }
        restoreHistoryProject(p, time: t)
        selection = .none
        selectedKeys = []
        changed()
        showToast("重做：\(history.undoLabel ?? "")")
    }

    private func restoreHistoryProject(_ restored: Project, time: Double) {
        endMediaWatch()
        let oldAudio = project.audio
        audioRequestID = UUID()
        project = restored
        // Rename belongs to the open document, not to its editor undo history.
        project.name = documentName
        currentTime = max(0, min(time, restored.duration))
        if oldAudio != restored.audio { attachAudioPlayer() }
        if isPlaying { startAudioPlayback() }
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
        pasteSelection(clipboard,offset:offset,asDuplicate:false)
    }

    func duplicateSelected() {
        let source: Clipboard
        switch selection {
        case .layer(let id): source = Clipboard.copyLayer(id,from:project,includeBones:true)
        case .bone(let id): source = Clipboard.copyBones(id,from:project)
        case .none: showToast("先选中一个图层或骨骼",error:true); return
        }
        // Duplicate does not overwrite the user's prior pasteboard, including
        // in the no-selection case. Failed edits create no history entries.
        pasteSelection(source,offset:Vec2(40,40),asDuplicate:true)
    }

    private func pasteSelection(_ source: Clipboard, offset: Vec2, asDuplicate: Bool) {
        var candidate = project
        let ids = Clipboard.paste(source,into:&candidate,layerOffset:offset,boneOffset:Vec2(0,40))
        guard let first = ids.first else { showToast("剪贴板为空或依赖不完整",error:true); return }
        do { try ProjectFile.validate(candidate) }
        catch { showToast("粘贴失败：" + error.localizedDescription,error:true); return }
        let label = asDuplicate ? "创建副本" : "粘贴"
        mutate(label:label,coalesce:0) { $0 = candidate }
        let bonesOnly = source.layers.isEmpty
        selection = bonesOnly ? .bone(first) : .layer(first)
        let unit = bonesOnly ? "根骨骼" : "个图层"
        showToast("已" + label + " · \(ids.count) " + unit)
    }

    func copyBranch(_ id:UUID) {
        do {
            let snapshot = try LayerTransfer(id,from:project)
            branchClipboard = snapshot
            showToast("已复制分支" + snapshot.summary)
        } catch {
            // Never paste an earlier character believing this copy succeeded.
            branchClipboard = nil
            showToast(error.localizedDescription,error:true)
        }
    }

    func pasteBranch(mirrored:Bool = false,offset:Vec2 = .zero) {
        guard let snapshot = branchClipboard else { showToast("请先复制分支",error:true); return }
        do {
            var candidate = project
            let root = try snapshot.paste(into:&candidate,offset:offset,mirrored:mirrored)
            let label = mirrored ? "镜像粘贴分支" : "粘贴分支"
            mutate(label:label,coalesce:0) { $0 = candidate }
            selection = .layer(root)
            showToast("已" + label + " · " + snapshot.summary)
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func mirrorBranch(_ id:UUID) {
        do {
            var candidate = project
            let group = try LayerTransfer.mirror(id,in:&candidate)
            mutate(label:"水平镜像分支",coalesce:0) { $0 = candidate }
            selection = .layer(group)
            showToast("已用独立组水平镜像，原画与动画键未改写")
        } catch { showToast(error.localizedDescription,error:true) }
    }

    func flipSelected() {
        guard case .layer(let id) = selection else { showToast("先选中一个图层", error: true); return }
        if let item = project.layer(id), item.parentID == nil,
           item.kind != .vector || !item.rigDriverIDs.isEmpty || item.hasPaintKeys ||
           !item.maskStencils.isEmpty || item.art?.shapes.contains(where:{ $0.gradient != nil }) == true {
            mirrorBranch(id)
            return
        }
        mutate(label: "水平翻转") { Mirror.flipLayer(id, in: &$0) }
        showToast("已水平翻转")
    }

    func swapPoseSides() {
        do {
            let count = try swapNamedPoseFrame()
            showToast("已在当前帧交换 \(count) 对骨骼")
        } catch { showToast(error.localizedDescription,error:true) }
    }

    // MARK: - Weight tools / cutout

    func smoothWeights(passes: Int = 1) {
        guard case .layer(let id) = selection else { return }
        guard project.layer(id)?.hasPointRig != true else { showToast("请在逐点绑定中编辑柔性骨组。",error:true); return }
        mutate(label: "平滑权重") { WeightTools.smooth(project: &$0, layerID: id, passes: passes) }
        showToast("已平滑权重")
    }

    func mirrorWeights() {
        guard case .layer(let id) = selection else { return }
        guard project.layer(id)?.hasPointRig != true else { showToast("请在逐点绑定中编辑柔性骨组。",error:true); return }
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
            let pixels = png.base64EncodedString()
            if !p.forkSharedImage(id,replacing:pixels) {
                if let ai = p.assets.firstIndex(where: { $0.id == aid }) { p.assets[ai].pngBase64 = pixels }
                PortableMedia.sourceEdited(aid, in: &p)
            }
            p.layers[i].bounds = b
            p.layers[i].pivot = b.center
            p.layers[i].weightOverrides = nil
        }
        showToast("已去掉背景")
    }
    func changed() {
        revision += 1
        advanceDraftReferenceVersion()
        if currentTime > project.duration { currentTime = project.duration }
        renderer?.prewarm(project: project)
        scheduleAutosave()
    }
    private func scheduleAutosave() {
        scheduleDocumentAutosave()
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
        if project.autoFreezePoses == true {
            writePose([.init(id,key,value)],at:currentTime,label:key == .rotation ? "旋转骨骼" : "骨骼属性")
            return
        }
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
        if let root = project.layer(layerID), CelExposure.isTrack(root) {
            // The generic 1/60 s merge tolerance would overwrite adjacent
            // exposures at 120 or 240 fps and desynchronise the zero anchor.
            let time = currentTime
            if runCelEdit("切换画格", { candidate in
                try CelExposure.chooseDrawing(rootID: layerID, index: index, at: time, in: &candidate)
                return layerID
            }), let snapped = try? CelExposure.frameTime(time, in: project) {
                scrub(to: snapped)
            }
            return
        }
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
    /// Clear the active stage as a single undoable edit. Never create/delete
    /// a document, unlink a physical file or reset the conversation.
    func clearCanvasInPlace() -> String {
        guard !filmAgent.isRunning, !filmAgent.hasDrawingHold, !baking, !isRecording,
              !portableMediaBusy, !inputActive, exportTask == nil, !renderQueue.isRunning else {
            return "请先结束当前制作、编辑、录音或导出，再清空画布。"
        }
        let original = project
        var blank = Project(name: original.name)
        blank.canvasWidth = original.canvasWidth
        blank.canvasHeight = original.canvasHeight
        blank.duration = original.duration
        blank.loop = original.loop
        blank.fps = original.fps
        if let denominator = original.frameRateDenominator {
            do { try blank.setFrameRate(numerator: original.fps, denominator: denominator) }
            catch { return "无法保留当前帧率，画布未改动。" }
        }
        // Independent resources and sound remain in the document; the stage,
        // its animation, camera and background are emptied.
        blank.assets = original.assets
        blank.swatchBook = original.swatchBook
        blank.styleLibrary = original.styleLibrary
        blank.audio = original.audio
        blank.audioArrangement = original.audioArrangement
        blank.voiceCues = original.voiceCues
        blank.microphoneDial = original.microphoneDial
        blank.controllerDial = original.controllerDial
        blank.filmMaster = original.filmMaster
        blank.markers = original.markers
        guard (try? ProjectFile.validate(blank)) != nil else {
            return "无法验证清空后的工程，原画布未改动。"
        }
        guard blank != original else { return "画布已经是空白的。" }
        pause()
        history.record(current: original, time: currentTime, label: "清空画布", coalesce: 0)
        restoreHistoryProject(blank, time: 0)
        selection = .none
        selectedKeys = []
        selectedPoint = nil
        selectedMarker = nil
        weightBoneID = nil
        trackBrowser = nil
        lastPlan = PlanSpec()
        lastReport = nil
        lastPlanStart = 0
        lastPlanEnd = 0
        lastStudioReceipt = nil
        lastPictureResult = nil
        fitView()
        changed()
        return "已清空画布。当前工程、素材库和音轨保留，可撤销。"
    }

    func clearAnimation() {
        mutate { p in ActionApplier.clearAnimation(&p) }
        showToast("已清空动画")
    }
}


/// CADisplayLink retains its target; the clock must not keep a closed window's model alive.
@MainActor
private final class PlaybackDisplayTarget: NSObject {
    weak var model: AppModel?

    init(model: AppModel) { self.model = model }

    @objc func pulse(_ link: CADisplayLink) {
        guard let model else { link.invalidate(); return }
        model.tick(link)
    }
}
