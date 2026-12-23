#if ANIMUSE_CONTROLLER_HOST
import Foundation

// Only the platform surfaces are replaced. run.sh compiles the actual chat
// methods, StudioHandoff, StudioReview, PreparedPlan and ExportOptions. These
// probes record the *request* to an exporter; they do not simulate a render.
enum PlannerKind: String { case builtin, onDevice, cloud }
enum OnDevicePlannerSupport { static let available = false }
func makeOnDevicePlanner() -> (any Planner)? { nil }
// Never create or replace a real user's application log from a host run.
enum DiagLog {
    static func redacted(_ input:String) -> String { "" }
    static func note(_ channel: String, _ text: String) {}
    static func error(_ channel: String, _ text: String) {}
    static func step(_ channel: String, _ text: String) {}
}
struct FilmAgentState { var isRunning = false, hasDrawingHold = false }
struct FilmAgentAssets { var previewOnly = false; var draft: String? = nil }

@MainActor
final class AppModel {
    struct Queue { var isRunning = false }
    @MainActor final class PreviewHost { let previewFrames = PreviewFrameCache<Int>() }
    var renderer: PreviewHost? = PreviewHost()
    // Isolated persistent domain; tests never write application preferences.
    let deskSuite = "AnimuseDeskHost." + UUID().uuidString
    lazy var deskStore = EditorDesk.Store(UserDefaults(suiteName:deskSuite)!)
    var deskBook = EditorDesk.Book(), deskLayout = EditorDesk.Layout()
    var tool = Tool.rotate, panel = Panel.ai, panelHeight = 300.0, pointMode = PointMode.move
    var deskOpen = false, showAdvanced = false, inputActive = false, isRecording = false, baking = false
    var traceSettings = TraceSettings(), traceLog = StudioTrace.Log(), onionFrames = 2, onionOpacity = 0.3
    var showBones = true, onionSkin = false, clipboard = Clipboard(), selectedMarker: UUID?
    var editorDirector: DirectorRequest?, chatDirector: DirectorRequest?
    // Pipeline and media have their own host tests. This spy only proves that
    // sendChat routes the request once and keeps editor state out of the route.
    var conversationFilmRequests: [DirectorRequest] = []
    var conversationFilmPreviews: [Bool] = []
    var expectingDrawerPreview = false
    func runConversationFilm(_ request: DirectorRequest,assets: FilmAgentAssets = .init()) async {
        if expectingDrawerPreview {
            precondition(isPlanning && !chatBusy && assets.previewOnly && assets.draft == chatDraft)
        } else { precondition(chatBusy && !isPlanning) }
        conversationFilmRequests.append(request)
        conversationFilmPreviews.append(assets.previewOnly)
    }
    var branchClipboard: LayerTransfer?
    func togglePlay() { isPlaying.toggle() }
    func mutate(label:String = "编辑",coalesce:Double = 0.6,_ edit:(inout Project)->Void) {
        history.record(current:project,time:currentTime,label:label,coalesce:coalesce); edit(&project); changed()
    }
    var chatBook = ChatTaskBook(), savedChatBook: ChatTaskBook?
    var chatTaskStore = ChatTaskStore(folder:FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    var chatTaskDirty = false, restoringChatTask = false, chatBookUnavailable = false
    var chatTaskSaveWork: DispatchWorkItem?, previewScenario: String?
    var windowChatBooks: [String:(book:ChatTaskBook, original:ChatTaskBook?)] = [:]
    var chatTaskReview: (id:UUID,destination:ChatTaskDestination)?
    var chatTaskPlans: [UUID:(revision:Int,plan:PlanSpec)] = [:]
    var miMoAPIKey = "", chatCloudScope = UUID(), filmAgent = FilmAgentState(), filmAgentTask: Task<Void,Never>?
    var project = SampleProject.blank(), revision = 0, documentEpoch = UUID()
    var trackBrowser: TimelineFinder.Window?
    var weightBoneID: UUID?, audioRequestID = UUID()
    var documentName: String { project.name }
    func attachAudioPlayer() {}
    func startAudioPlayback() {}
    var selection = Selection.none, selectedPoint: PointRef?, selectedKeys: Set<TimelineKey> = []
    var currentTime = 0.0, lastPlanEnd = 0.0, lastPlanStart = 0.0
    var isPlaying = false, chatBusy = false, isPlanning = false, showReplyCard = false, showChatProjects = false
    var filmConfigurationID = UUID()
    var plannerKind = PlannerKind.builtin, cloudProvider = CloudProvider.openAI, cloudAPIKey = "", cloudModel = ""
    var cloudModelInfo: [String:CloudWire.ModelInfo] = [:]
    func cloudGeneration(for model:String) -> CloudWire.Generation { .init(requiredMaxTokens:64000) }
    var resolvedCloudModel = "", cloudBaseURL = "", detecting = false, lookupCount = 0
    var keyboardDismissRequest = 0, chatDraft = "", chatMessages: [ChatMessage] = [], chatImportKind = ""
    var suggestions: [String] = [], notices: [String] = []
    var lastStudioReceipt: StudioReceipt?
    var lastPictureResult: StudioPictureQC.Receipt?
    var pictureRunID: UUID?
    var lastReport: ApplyReport?, lastPlan = PlanSpec(), history = History()
    var pendingStudioReview: StudioReview?, pendingStudioHandoff: StudioHandoff?
    var speechTicket = UUID()
    var videoFaceDetector: VideoFace.Detector?
    var hostSpeech: ((String) -> Void)?
    var speechQueue: [(text: String, at: Double, style: String)] = [], speechTask: Task<Void,Never>?
    var renderQueue = Queue(), exportTask: UUID?, exportRequests: [ExportOptions] = []
    var fileDeskHost = FileDeskHost()
    var studioRunTestQueue:BatchRenderQueue?, studioRunTestLibrary:DocumentLibrary?
    var studioDispatchTestTransport:AnyClass?, studioToolSessionTestTransport:AnyClass?, detectedModels:[String] = []
    var animationAgentTestTransport: AnyClass?
    var docID:String?, filmInstallationInProgress = false
    var imported: [URL] = []
    var taskTestPlanner: CloudPlanner?
    func ensureCloudModel() async -> String? { lookupCount += 1; return taskTestPlanner?.model }
    func changed() { revision += 1 }
    func savePlannerSettings() {}
    func createDocument(_ p: Project, carryingChat: Bool = false) -> Bool { fatalError("unexpected document creation") }
    func saveCurrentDocument() -> Bool { fatalError("unexpected save") }
    func cutoutSelected() { fatalError("unexpected cutout") }
    func showToast(_ text: String, error: Bool = false) { notices.append(text) }
    var mergedTimeline = false
    var zeroReturn:(epoch:UUID,time:Double)?
    var viewCenter:Vec2?, viewZoom = 1.0, viewRotation = 0.0
    func play() { isPlaying = true }
    func pause() { isPlaying = false }
    func scrub(to time: Double) { currentTime = time }
    func selectBone(_ id:UUID?) { selection = id.map(Selection.bone) ?? .none }
    func undo() {
        if let value = history.undo(current: project, time: currentTime) {
            endMediaWatch()
            project = value.0; currentTime = value.1; changed()
        }
    }
    func redo() { fatalError("unexpected redo") }
    // Match the window's existing stop boundary. Production PSD refresh
    // (including its file reads and owner checks) runs unchanged in this host.
    var mediaWatchTask:Task<Void,Never>?
    var watchedMedium:PortableMedia.Target?
    var watchedMediaTargets = Set<PortableMedia.Target>()
    var drag:Bool?
    var strokePoints = [Vec2]()
    func endMediaWatch() {
        mediaWatchTask?.cancel(); mediaWatchTask = nil; watchedMedium = nil; watchedMediaTargets = []
    }
    func startExport(options: ExportOptions) { exportRequests.append(options); exportTask = UUID() }
    func importEXR(from url: URL) async { imported.append(url) }
    func speak(_ text: String, at: Double, style: String) async {
        guard let hostSpeech else { fatalError("unexpected speech") }
        hostSpeech(text)
    }
}

extension StudioChatTests {
    /// Drive the actual chat controller, not only the local parser. This host
    /// records calls at the exporter boundary. SequenceColorTests covers bytes.
    @MainActor static func sequenceController28() async {
        let vm = AppModel()
        vm.project.duration = 1; vm.project.fps = 24
        let source = vm.project
        let before = total, failuresBefore = failures.count
        let profiles: [(String, SequenceColor)] = [
            ("Rec.709",.linearSRGB), ("P3",.linearP3), ("Rec.2020",.linearRec2020),
            ("ACEScg",.linearACEScg), ("非线性 sRGB",.gammaSRGB)
        ]
        let orders = [[0,1,2],[0,2,1],[1,0,2],[1,2,0],[2,0,1],[2,1,0]]
        func review(_ text: String, _ color: SequenceColor, _ codec: EXRCompression, _ full: Bool) async {
            let count = vm.exportRequests.count
            await vm.sendChat(text)
            guard let gate = vm.pendingStudioHandoff,
                  case .sequence(let o, let passes) = gate.kind else {
                check(false,"O09 no reviewed sequence: " + text)
                return
            }
            check(gate.inChat && passes == 1 && o.format == .exrSequence &&
                  o.sequenceColor == color && o.exrCompression == codec && o.exrFloat32 == full &&
                  o.sequenceFrames == (0..<13) && o.fps == 24 && !o.includeAudio &&
                  !o.splitLayerComps && !o.requiresEXRBackplate, "O09 resolved options: " + text)
            check(vm.exportRequests.count == count && vm.exportTask == nil &&
                  vm.project == source && !vm.history.canUndo, "O09 no early write: " + text)
            vm.finishStudioHandoff(gate,confirm:true)
            vm.finishStudioHandoff(gate,confirm:true)
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.count == count+1 &&
                  vm.exportRequests.last == o && vm.project == source, "O09 exactly once: " + text)
            vm.exportTask = nil
            vm.chatMessages.removeAll()
        }
        for (name,profile) in profiles {
            for codec in EXRCompression.allCases {
                for full in [false,true] {
                    let tokens = [name,codec.rawValue.uppercased(),full ? "32位" : "16位"]
                    for order in orders {
                        let command = "导出 EXR " + order.map { tokens[$0] }.joined(separator:" ") + " 范围0到12帧"
                        await review(command,profile,codec,full)
                    }
                }
            }
        }
        await review("导出 EXR ZIP sRGB 32位 范围0到12帧",.linearSRGB,.zip,true)
        await review("导出 EXR ZIPS sRGB 32位 范围0到12帧",.linearSRGB,.zips,true)
        await review("导出 EXR ZIP 32位 sRGB（非线性） 范围0到12帧",.gammaSRGB,.zip,true)
        await review("导出 EXR sRGB (gamma-encoded) ZIP 32-bit 范围0到12帧",.gammaSRGB,.zip,true)
        await review("保存成 OpenEXR ZIP 32位 ACEScg 范围0到12帧",.linearACEScg,.zip,true)
        await review("导出 EXR ZIPS Display P3 32位 范围0到12帧",.linearP3,.zips,true)
        check(vm.exportRequests.count == 366,"O09 every requested combination reached startExport")
        let completed = vm.exportRequests.count
        let valid = "导出 EXR ACEScg ZIP 32位 范围0到12帧"
        for stale in [false,true] {
            await vm.sendChat(valid)
            guard let gate = vm.pendingStudioHandoff else { check(false,"O09 missing cancel gate"); continue }
            if stale { vm.revision += 1 }
            vm.finishStudioHandoff(gate,confirm:stale)
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.count == completed,
                  "O09 cancel/stale must not start")
        }
        for invalid in ["导出 EXR ZIP 32位 P3 ACEScg","导出 EXR ZIP 32位 ZIPS","导出 EXR ZIP 32位 16位",
                        "导出 EXR ZIP 32位 范围0到24帧","导出 EXR 非线性 sRGB ZIP 32位 浮点底片",
                        "导出 EXR ZIP 32位 /tmp/example.exr","不要导出 EXR ZIP 32位"] {
            await vm.sendChat(invalid)
            check(vm.pendingStudioHandoff == nil && vm.pendingStudioReview == nil &&
                  vm.exportRequests.count == completed && vm.project == source, "O09 refusal: " + invalid)
        }
        check(vm.lookupCount == 0 && vm.conversationFilmRequests.isEmpty && vm.imported.isEmpty,
              "O09 no other service or film route")
        if failures.count == failuresBefore {
            print("PASS O09 sendChat: \(total-before) checks; 366 exact approvals, double-tap, stale, cancel, refusal. Export request spy only.")
        }
    }

    @MainActor static func editorController() async throws {
        await sequenceController28()
        // No provider: spy only on the exact jump from the drawer to
        // production. A manual preview must not commit, render or discard lines.
        do {
            let vm = AppModel(), before = vm.project
            vm.plannerKind = .cloud
            vm.cloudAPIKey = "never-send"
            vm.expectingDrawerPreview = true
            let film = "做一段 8 秒小兔短片"
            let paragraph = "剧情成片：小兔走来。小兔说：“等等我。”。小兔挥手。"
            for (prefix,body,local) in [("",film+"，旁白：“不要上传，只是台词。”",false),
                                        ("只用本机，",film+"，0秒 小兔台词：“等等我。”",true),
                                        ("Agent：",paragraph,false),("预演：仅本机，Agent：",paragraph,true),
                                        ("",film+"，旁白：“未闭合",false),
                                        ("",film+"，不上云，主角台词：“等等我。”",true)] {
                let count = vm.conversationFilmRequests.count
                vm.chatDraft = prefix+body
                await vm.generateAnimation(vm.chatDraft,inChat:false)
                check(vm.conversationFilmRequests.count == count+1 && vm.conversationFilmRequests.last?.brief == body &&
                      vm.conversationFilmRequests.last?.localOnly == local && vm.conversationFilmPreviews.last == true &&
                      vm.editorDirector == nil && vm.chatDirector == nil && vm.chatDraft == prefix+body,
                      "drawer sends the complete request only to a preview transaction: "+prefix)
                check(vm.lookupCount == 0 && vm.exportRequests.isEmpty && vm.project == before && !vm.chatBusy && !vm.isPlanning,
                      "preview dispatch alone does not render, edit or discover models")
            }
            let count = vm.conversationFilmRequests.count
            await vm.generateAnimation("只用本机，"+film,inChat:false)
            check(vm.conversationFilmRequests.count == count && vm.editorDirector?.brief == film &&
                  vm.editorDirector?.localOnly == true && vm.lookupCount == 0,
                  "silent manual plan stays in a local-only review even after the prefix is removed")
        }
        for pitch in ["生成一段武松打虎的动画视频，影视级", "做个动画：小兔子在雨里回家，导出 MP4",
                      "Create a 12-second animated short about a robot", "动画制作: 橘猫等车", "给我来一支动画短片",
                      "用这张图做一段 8 秒的动画短片", "根据附件的照片，制作一支动画片",
                      "只用本机做一段武松打虎动画短片", "offline: make a short film"] {
            check(DirectorRequest.routes(pitch), "routes a plain filmmaking request: " + pitch)
        }
        // A title alone does not ask for a film to be made: the route needs a making
        // verb, a wanted film or an attachment, and a film word (0ac6605).
        check(!DirectorRequest.routes("武松打虎") && DirectorRequest.routes("做一段武松打虎动画"),
              "a bare story title is not a new film")
        for command in ["检查武松打虎短片的第一个镜头", "导出当前动画为视频", "打开动画导演",
                        "给图层小兔制作行走关键帧", "生成当前角色的待机动画", "武松打虎的故事讲了什么？",
                        "制作流程：相机键", "怎么做一段动画短片？", "帮我分析这部电影的分镜",
                        "把这段视频导出 MP4", "用这张照片给图层换背景", "export current animation as a video", "animate current layer"] {
            check(!DirectorRequest.routes(command), "editing, questions and inspection are not new renders: " + command)
        }
        for inChat in [true, false] {
            let vm = AppModel(); vm.project.fps = 24; vm.project.duration = 5
            let original = vm.project
            func send(_ s: String) async {
                if inChat { await vm.sendChat(s) }
                else { await vm.generateAnimation(s, inChat: false) }
            }
            let filmPrompt = "生成一段武松打虎的动画视频，影视级"
            if inChat {
                await send(filmPrompt)
                check(vm.conversationFilmRequests.map(\.brief) == [filmPrompt] &&
                      vm.chatDirector == nil && vm.editorDirector == nil && vm.project == original && !vm.chatBusy,
                      "plain film sentence dispatches once without a modal; spy does not claim rendering")
            }
            if inChat {
                vm.plannerKind = .cloud
                vm.cloudAPIKey = "never-send"
                await send("离线：" + filmPrompt)
                check(vm.conversationFilmRequests.count == 2 && vm.conversationFilmRequests.last?.localOnly == true &&
                      vm.lookupCount == 0, "explicit offline filmmaking cannot discover or call a cloud model")
                vm.plannerKind = .builtin
                // The chat hands every film request to the conversation film and
                // marks a preview on it (b08279a); the separate chat review sheet is
                // gone (1df0766). "Never auto-renders" is the preview mark.
                await send(filmPrompt + "，但先不要导出")
                check(vm.conversationFilmRequests.count == 3 && vm.conversationFilmPreviews.last == true &&
                      vm.conversationFilmRequests.last?.localOnly == false && vm.chatDirector == nil &&
                      vm.editorDirector == nil && vm.project == original,
                      "the conversation never auto-renders an explicit no-export request")
                let timed = "生成 6 秒小狐狸和小兔的短片，1秒 小狐狸台词：“当前工程不要导出”；3秒 小兔台词：“不要上传，只是台词”"
                await send(timed)
                check(vm.conversationFilmRequests.last?.brief == timed &&
                      vm.conversationFilmRequests.last?.localOnly == false && vm.conversationFilmPreviews.last == false &&
                      vm.chatDirector == nil && vm.project == original,
                      "quoted commands do not hijack the real sendChat film route")
                await send("预演：" + timed)
                check(vm.conversationFilmRequests.last?.brief == timed && vm.conversationFilmPreviews.last == true &&
                      vm.chatDirector == nil && vm.lookupCount == 0,
                      "speech preview stays in dedicated no-TTS controller, not the old shot-only sheet")
            }
            await send(inChat ? "预演：" + filmPrompt : filmPrompt)
            check(vm.conversationFilmRequests.count == (inChat ? 6 : 0) && (!inChat || vm.conversationFilmPreviews.last == true) &&
                  vm.chatDirector == nil, "manual review never starts one-shot film")
            let direction = inChat ? vm.conversationFilmRequests.last : vm.editorDirector
            check(direction != nil && vm.project == original && vm.lookupCount == 0 && vm.exportRequests.isEmpty,
                  "film brief opens review without auto-export, silent asset substitution or network discovery")
            vm.editorDirector = nil
            if let request = direction {
                // The fixture has no authored scenery; the app's pipeline draws its
                // own sets and passes them as originalSets.
                let candidate = try DirectorStage.compile(.fixture,brief:request.brief,seconds:12,
                    sources:[.drawing(DirectorFixture.drawing),.drawing(DirectorFixture.drawing)],original:original,includeScenery:false)
                check(candidate.markersList.count == 6 && candidate.layers.filter({$0.kind == .group}).count == 2,
                      "six cut fixture creates two independent character stacks")
                let camera = candidate.camera
                for cut in DirectorBoard.fixture.cuts(12).dropLast() {
                    let final = Double(cut.upperBound-1)/24
                    let next = Double(cut.upperBound)/24
                    let recipe = FilmExposure(angle:360,samples:12,grain:0,phase:0.5,readout:1)
                    let rays = try FilmExposureRenderer.times(project:candidate,time:final,recipe:recipe)
                    for track in [camera.x,camera.y,camera.zoom] {
                        let value = track.value(at:final)
                        check(rays.allSatisfy { $0 >= final && $0 < next && abs(track.value(at:$0)-value) < 1e-9 },
                              "C12 outgoing exposure cannot see the next Agent lens")
                    }
                }
                let score = try DirectorBoard.fixture.music(12)
                check(score.clips.count == 7, "music bed and per-shot accents")
            }
            let command = "新建画格轨 QA123；曝光表 QA123 12 帧起 8 帧 空白"
            await send(command)
            guard let preview = vm.pendingStudioReview else { check(false, "missing \(inChat) controller preview"); continue }
            check(vm.project == original && !vm.history.canUndo && !vm.chatBusy && !vm.isPlanning, "controller preflight is read-only")
            await send("导出 EXR")
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty, "cannot interleave export and edit")
            vm.finishStudioReview(preview, apply: true)
            check(vm.history.undoStack.count == 1 && vm.project == preview.proposed, "same candidate committed through controller")
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            await send("检查图层 QA123")
            guard let inspection = vm.pendingStudioHandoff, case .inspection(let response) = inspection.kind else {
                check(false, "no grounded inspection"); continue
            }
            check(vm.lookupCount == 0 && response.contains("12→1") && response.contains("20→0") && response.contains("2 稿"),
                  "inspection bypasses configured cloud and displays actual zero-indexed exposures")
            vm.finishStudioHandoff(inspection, confirm: false)
            vm.plannerKind = .builtin
            await send("撤销")
            check(vm.project == original && !vm.history.canUndo, "one undo, inspection not in history")
            await send("导出 EXR ACEScg")
            guard let pending = vm.pendingStudioHandoff, case .sequence(let recipe, let passes) = pending.kind else {
                check(false, "no export review"); continue
            }
            check(vm.exportRequests.isEmpty && recipe.format == .exrSequence && recipe.sequenceColor == .linearACEScg &&
                  !recipe.includeAudio && passes == 1, "model result cannot start sequence render")
            vm.finishStudioHandoff(pending, confirm: false)
            vm.finishStudioHandoff(pending, confirm: true)
            check(vm.exportRequests.isEmpty, "cancelled sequence cannot be replayed")
            await send("导出 EXR ACEScg")
            guard let stale = vm.pendingStudioHandoff else { check(false, "no stale proposal"); continue }
            vm.revision += 1
            vm.finishStudioHandoff(stale, confirm: true)
            check(vm.exportRequests.isEmpty, "refuse stale sequence")
            await send("导入 EXR")
            guard let picker = vm.pendingStudioHandoff else { check(false, "no EXR picker"); continue }
            vm.finishStudioHandoff(picker, confirm: true, selectedFile: URL(string: "https://example.invalid/file.exr"))
            check(vm.imported.isEmpty, "refuse non-file picker URL")
            await send("导入 EXR")
            guard let second = vm.pendingStudioHandoff else { check(false, "no repeated picker"); continue }
            vm.finishStudioHandoff(second, confirm: true, selectedFile: URL(fileURLWithPath: "/tmp/fixture.exr"))
            for _ in 0..<20 where vm.imported.isEmpty { await Task.yield() }
            check(vm.imported.count == 1, "one local picker handoff; decoder not exercised here")
            await send("导出 PNG Display P3")
            guard let file = vm.pendingStudioHandoff else { check(false, "missing PNG review"); continue }
            vm.finishStudioHandoff(file, confirm: true)
            vm.finishStudioHandoff(file, confirm: true)
            check(vm.exportRequests.count == 1 && vm.exportRequests.first?.format == .pngSequence &&
                  vm.exportRequests.first?.sequenceColor == .linearP3 && vm.exportRequests.first?.fps == 24,
                  "single approved PNG Display P3 request at actual fps")
            await send("导出 EXR")
            check(vm.pendingStudioHandoff == nil && vm.exportRequests.count == 1, "never replace ongoing export")
            vm.exportTask = nil
            vm.project.layers.append(Layer(name: "剪影", kind: .vector))
            try vm.project.addLayerComp(name: "A", isolating: [vm.project.layers[0].id])
            try vm.project.addLayerComp(name: "B", isolating: [vm.project.layers[0].id])
            await send("导出所有图层组合 EXR ACEScg 32位")
            guard let split = vm.pendingStudioHandoff, case .sequence(let o, let n) = split.kind else {
                check(false, "missing split review"); continue
            }
            check(o.splitLayerComps && o.exrFloat32 && n == 2, "two saved layer comps in one explicit recipe")
            vm.finishStudioHandoff(split, confirm: true)
            check(vm.exportRequests.last == o && vm.exportRequests.count == 2, "passed exact approved recipe to native entry point")
        }
    }
}
#endif

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func professionalController() async throws {
        for inChat in [true, false] {
            let vm = AppModel(); vm.project = professionalStage()
            let original = vm.project
            func send(_ s: String) async { await vm.generateAnimation(s, inChat: inChat) }
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            for (name,tool) in [("打开实时面捕",StudioTool.face),("打开 Moho 工程交换",.moho),
                                ("从 Moho 工程提取动作",.mohoAction),("打开面板 moho_action",.mohoAction),
                                ("打开 Lua 脚本工作台",.luaBounce),("打开 Lua 摇摆",.luaShake),("打开 Lua 环绕",.luaOrbit)] {
                await send(name)
                guard let gate = vm.pendingStudioHandoff, case .tool(let resolved) = gate.kind else {
                    check(false,"missing \(name) handoff"); continue
                }
                check(resolved == tool && gate.inChat == inChat && vm.lookupCount == 0 && vm.project == original,
                      "local route \(name) on \(inChat)")
                vm.finishStudioHandoff(gate, confirm:false)
                vm.finishStudioHandoff(gate, confirm:true)
                check(vm.imported.isEmpty && vm.exportRequests.isEmpty && vm.project == original && !vm.history.canUndo,
                      "tool handoff cannot trigger app effects even on replay")
            }
            await send("打开 Lua 环绕并导出")
            check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && vm.exportRequests.isEmpty,"mixed script request stays local")
            for text in ["从 Moho 工程提取动作；导出 GIF", "提取 Moho 工程动作 /private/clip.moho",
                         "导入秘密.asaction", "导出动作 walk.mohoaction", "不要从 Moho 工程提取动作"] {
                await send(text)
                check(vm.pendingStudioHandoff == nil && vm.lookupCount == 0 && vm.project == original &&
                      vm.imported.isEmpty && vm.exportRequests.isEmpty && !vm.history.canUndo,
                      "no handoff, model or mutation for \(text)")
            }
            vm.plannerKind = .builtin
            let command = "三维镜头 水平环绕 0；第2秒三维镜头 水平环绕 25度；IK链 尾尖 3节；第1秒IK链 尾尖 位置 170,140 权重 1；第1秒点群 窗 0:0,1 偏移 8,-3"
            await send(command)
            guard let preview = vm.pendingStudioReview else { check(false,"missing aggregate preview"); continue }
            check(preview.summary.count == 5 && vm.project == original && !vm.history.canUndo,"native preview no writes")
            vm.finishStudioReview(preview,apply:false)
            check(vm.project == original && !vm.history.canUndo,"cancel is lossless")
            await send(command)
            guard let apply = vm.pendingStudioReview else { check(false,"missing review before apply"); continue }
            vm.finishStudioReview(apply,apply:true)
            vm.finishStudioReview(apply,apply:true)
            check(vm.project == apply.proposed && vm.history.undoStack.count == 1,"review commits no more than once")
            await send("撤销")
            check(vm.project == original && !vm.history.canUndo,"undo across native tools")
            vm.scrub(to:1.27)
            await send("生成一张透明背景的 PNG")
            guard let gate = vm.pendingStudioHandoff, case .sequence(let recipe,let passes) = gate.kind else {
                check(false,"missing still PNG review"); continue
            }
            check(recipe.singlePNG && recipe.sequenceTransparent && recipe.sequenceFrames == 30..<31 &&
                  recipe.format == .pngSequence && !recipe.includeAudio && passes == 1 && vm.exportRequests.isEmpty,
                  "one playhead frame, no ZIP, before approval")
            vm.scrub(to:2)
            vm.finishStudioHandoff(gate, confirm:true)
            check(vm.exportRequests == [recipe],"export request pinned to reviewed frame")
            let action = StudioSequence.plan("生成一张透明背景的 PNG")!.actions[0]
            if case .sequence(let last,_) = try StudioHandoff.resolve(action,project:original,playhead:original.duration) {
                check(last.sequenceFrames == 143..<144,"duration endpoint uses last rendered frame")
            } else { check(false,"missing endpoint snapshot") }
            check((try? StudioHandoff.resolve(action,project:original,playhead:.nan)) == nil,"refuse nonfinite playhead")
            var invalid = action; invalid.text = "allComps"
            check(!StudioSequence.valid(invalid),"one still must not be a batch")
        }
    }
}
#endif
