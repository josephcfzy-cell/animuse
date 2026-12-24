"""Host checks for the composer transaction and drawer extent math.

Run: python3 ConversationSurfaceTests/verify.py    (override SWIFTC if needed)

The embedded Swift is a harness, not a SwiftUI substitute. Extract the actual
send guards and drawer geometry from production sources. Replace @State with
a reference box and the controller/importer with deterministic test doubles.
Only UITests/ConversationFilmUITests.swift on Apple tests actual presentation.
"""
import os
import subprocess
import tempfile
from pathlib import Path

ui = Path(__file__).resolve().parents[1] / "Animuse" / "UI"
p = (ui / "ChatView.swift").read_text()
c = (ui / "ContentView.swift").read_text()
probe=r'''
import Foundation

enum DiagLog {
    static func note(_ topic:String,_ line:String) {}
    static func error(_ topic:String,_ line:String) {}
}
enum ImmediateEditorCommand {
    case pause, clearCanvas
    static func parse(_ text:String,previous:[String]) -> Self? { nil }
}
@propertyWrapper final class Box<T> {
    var wrappedValue:T
    init(wrappedValue:T) { self.wrappedValue=wrappedValue }
}
@MainActor
final class Controller {
    var chatBusy = false, isPlanning = false, isRecording = false, inputActive = false
    var pendingStudioReview: UUID?, pendingStudioHandoff: UUID?
    var documentEpoch = UUID(), activeChatSessionID = UUID()
    var chatDraft = "", chatImportKind = ""
    var canChangeChatSession = true, sessionCapacityAvailable = true
    var toast: String?
    var chatBookUnavailable = false
    var filmConfigurationID=UUID(), revision=0
    var chatDirector:UUID?, editorDirector:UUID?
    var chatMessages=[String]()
    func showToast(_ text: String,error:Bool=false) { toast = text }
    var chatSessions: [UUID] { sessionCapacityAvailable ? [activeChatSessionID] : [activeChatSessionID, UUID()] }
    var chatSessionLimit = 2
    func newChatSession() -> Bool {
        guard sessionCapacityAvailable else { return false }
        activeChatSessionID = UUID()
        chatDraft = ""
        return true
    }
    enum Planner { case builtin, cloud }
    var effectivePlannerKind = Planner.builtin
    var isPlaying = false, showsToolDrawer = false
    func pause() { isPlaying = false }
    func play() { isPlaying=true }
    func filmDubbingOffer(basketID:UUID?) -> Offer? { nil }
    func continueFilmDubbing(_ id:UUID) async { preconditionFailure() }
    var didSend: [String] = []
    struct Offer { let id:UUID }
    var approvedID:UUID?, approvedBasket:UUID?, retries:[UUID] = []
    func filmDrawingOffer(basketID:UUID?) -> Offer? {
        guard let id=approvedID, basketID==approvedBasket else {return nil}
        return Offer(id:id)
    }
    func continueConversationFilm(_ id:UUID) async { retries.append(id) }
    var slowReply=false, didStart=false
    var filmAgent = FilmState()
    var deskLayout = Desk()
    var panelHeight:Double = 300
    struct FilmState {var isRunning = false, hasDrawingHold = false}
    struct Desk {var width=345}
    func sendChat(_ text:String,standaloneReviewConfiguration:UUID?,studyStyle:String?,
                  autoPortrait:Bool,pairedPortrait:Bool,wardrobePortrait:Bool) async {
        precondition(standaloneReviewConfiguration == nil)
        chatDraft=""; didStart=true
        if slowReply { try? await Task.sleep(nanoseconds:2_000_000_000) }
        if !Task.isCancelled { didSend.append(text) }
    }
}
@MainActor
final class Attachments {
    struct Item { let id = UUID() }
    var items = [Item]()
    var filmBasketID:UUID? { items.first?.id }
    var retries:[UUID] = []
    var isEmpty: Bool {
        get {items.isEmpty}
        set {items = newValue ? [] : [Item()]}
    }
    var isBusy=false,isPresenting=false, stopSubmission=false
    var pendingSoundConsent: UUID?
    var staged: [String] = []
    var interrupt: ((Controller, Attachments) -> Void)?
    func submit(_ raw:String,to vm: Controller,continuing: UUID? = nil) async -> Bool {
        if let continuing { retries.append(continuing); return false }
        if let interrupt {
            await Task.yield()
            interrupt(vm, self)
            return false
        }
        guard !isEmpty else { return false }
        if stopSubmission { return true }
        staged.append(raw); isEmpty = true
        return true
    }
}
@MainActor
final class Voice {
    var isPreparing = false, isListening = false, isFinishing = false
    var partial: ((String) -> Void)?, final: ((String) -> Void)?
    func start(_ partial: @escaping (String) -> Void, onFinal: @escaping (String) -> Void) {
        self.partial = partial; final = onFinal; isListening = true
    }
    func stop() {}
    func cancel() {}
}
@MainActor
struct SurfaceProbe {
    let vm = Controller(), attachments = Attachments(), voice = Voice()
    @Box var showTasks = false
    @Box var voiceObscured = false
    @Box var resumeVoicePlayback: UUID? = nil
    func resumeVoiceIfNeeded() {}
    func closeMoreMenu() {}
    @Box var submissionCancelling = false
    @Box var submitting = false
    @Box var submission: Task<Void, Never>? = nil
    @Box var inputFocused = true
    @Box var receiptVisible = true
    enum Phase {case active, background}
    @Box var scenePhase=Phase.active
    func cancelVoice() {}
'''
probe+=p[p.index('    private var sending: Bool'):p.index('    private var workspaceAccent:')]
probe+=p[p.index('    private func sendFromComposer'):p.index('\n}\n',p.index('    private func toggleVoice()'))]
probe+=r'''
    func styled(_ text:String){sendFromComposer(text,styleConfiguration:vm.filmConfigurationID)}
    func invoke(_ text:String){sendFromComposer(text)}
    func start(){startTask()}
    func dictate(){toggleVoice()}
    var blocked: Bool {taskChangeBlock != nil}
    func retry(_ id:UUID){sendFromComposer(vm.chatDraft,continuing:id)}
    func cancel(){cancelSubmission()}
    func settle() async {
        await Task.yield()
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while submitting {
            precondition(ContinuousClock.now < deadline, "composer lock did not release")
            await Task.yield()
        }
    }
}
@MainActor
struct PanelProbe {
    let vm = Controller()
    let side:Bool
    let left:Bool
    let available:CGSize
'''
probe+=c[c.index('    private var limits:'):c.index('    var body: some View {',c.index('    private var limits:'))]
probe+=r'''
    func test() {
        for drag in [-2000.0, -50.0, 0.0, 73.0, 1600.0] {
            let size=extent(.init(width:drag,height:drag))
            precondition(size >= 0 && size.isFinite)
            let space = side ? available.width : available.height
            if space > 0 {precondition(size < space, "\(size) consumes \(space)")}
            if side { precondition(size >= 316 && size <= 570) }
            saveExtent(size)
        }
    }
}
@main enum Checks {
    @MainActor static func main() async {
        for n in 0...2600 {
            PanelProbe(side:false,left:false,available:CGSize(width:390,height:n)).test()
            if n >= 560 {
                for left in [true,false] {PanelProbe(side:true,left:left,available:CGSize(width:n,height:310)).test()}
            }
        }
        print("PASS extracted PanelContainer.extent on 33415 layouts/drags")
        for i in 0..<19 {
            let view = SurfaceProbe(), vm = view.vm
            let initial = vm.activeChatSessionID
            vm.chatDraft = "preserve"
            let newAction = { view.start() } // Sheet opened before a competing operation.
            switch i {
            case 0: vm.chatBusy = true
            case 1: vm.isPlanning = true
            case 2: vm.isRecording = true
            case 3: vm.inputActive = true
            case 4: vm.filmAgent.isRunning = true
            case 5: vm.pendingStudioReview = UUID()
            case 6: vm.pendingStudioHandoff = UUID()
            case 7: vm.filmAgent.hasDrawingHold = true
            case 8: view.submitting = true
            case 9: view.attachments.isBusy = true
            case 10: view.attachments.isPresenting = true
            case 11: view.attachments.pendingSoundConsent = UUID()
            case 12: view.attachments.isEmpty = false
            case 13: vm.chatImportKind = "document"
            case 14: view.voice.isPreparing = true
            case 15: view.voice.isListening = true
            case 16: view.voice.isFinishing = true
            case 17: view.scenePhase = .background
            default: vm.canChangeChatSession = false
            }
            newAction()
            precondition(view.blocked && vm.activeChatSessionID == initial && vm.chatDraft == "preserve")
        }
        let start = SurfaceProbe(), old = start.vm.activeChatSessionID
        start.vm.chatDraft = "old"
        start.start()
        precondition(start.vm.activeChatSessionID != old && start.vm.chatDraft.isEmpty && !start.inputFocused)
        precondition(start.vm.toast?.contains("画布") == true)
        let ephemeral = SurfaceProbe()
        ephemeral.vm.chatBookUnavailable = true
        ephemeral.start()
        precondition(ephemeral.vm.toast?.contains("临时") == true)
        start.vm.sessionCapacityAvailable = false
        start.vm.chatDraft = "don't evict"
        start.start()
        precondition(start.showTasks && start.vm.chatDraft == "don't evict")
        print("PASS extracted task entry: 19 late blockers, new blank task, temporary warning, full-list fallback")
        for i in 0..<7 {
            let view = SurfaceProbe()
            view.vm.chatDraft = "same"
            if i == 1 {
                view.attachments.isEmpty=false
                view.attachments.interrupt = { vm, _ in vm.activeChatSessionID = UUID() }
            }
            if i == 2 { view.vm.slowReply = true }
            if i == 3 { view.showTasks = true }
            if i == 4 { view.vm.pendingStudioReview = UUID() }
            view.invoke("same")
            if i == 0 { view.vm.activeChatSessionID = UUID() }
            if i == 2 {
                while !view.vm.didStart { await Task.yield() }
                view.vm.activeChatSessionID = UUID()
                view.cancel()
            }
            if i == 5 { view.showTasks = true }
            if i == 6 { view.vm.pendingStudioReview = UUID() }
            await view.settle()
            precondition(view.vm.didSend.isEmpty && view.attachments.staged.isEmpty)
            precondition(view.vm.chatDraft == (i == 2 ? "" : "same"))
        }
        for i in 0..<4 {
            let v = SurfaceProbe()
            v.dictate()
            if i == 0 { v.vm.activeChatSessionID = UUID() }
            v.voice.partial?("draft")
            v.voice.final?("dictated")
            if i == 1 { v.vm.activeChatSessionID = UUID() }
            if i == 2 { v.voiceObscured = true }
            await v.settle()
            if i == 0 { precondition(v.vm.chatDraft.isEmpty) }
            precondition(v.vm.didSend == (i == 3 ? ["dictated"] : []))
        }
        print("PASS 7 stale/session/modal submits, 4 dictation cases including late callbacks")
        for i in 0..<12 {
            let view = SurfaceProbe()
            let vm = view.vm, a = view.attachments
            switch i {
            case 0: vm.chatBusy=true
            case 1: vm.isPlanning=true
            case 2: vm.isRecording=true
            case 3: vm.inputActive=true
            case 4: vm.filmAgent.isRunning=true
            case 5: vm.pendingStudioReview=UUID()
            case 6: vm.pendingStudioHandoff=UUID()
            case 7: a.isPresenting=true
            case 8: a.isBusy=true
            case 9: a.isEmpty=false; a.stopSubmission=true
            default: break
            }
            view.invoke(i == 10 ? "\n  " : "test")
            if i==11 { vm.documentEpoch=UUID() }
            await view.settle()
            precondition(vm.didSend.isEmpty && a.staged.isEmpty)
        }
        let normal=SurfaceProbe()
        normal.invoke("first"); await normal.settle()
        precondition(normal.vm.didSend == ["first"] && !normal.inputFocused)
        let empty=SurfaceProbe()
        empty.attachments.isEmpty = false
        empty.invoke(""); await empty.settle()
        precondition(empty.vm.didSend.isEmpty && empty.attachments.staged == [""])
        let media=SurfaceProbe()
        media.attachments.isEmpty = false
        media.invoke("caption");await media.settle()
        precondition(media.vm.didSend.isEmpty && media.attachments.staged == ["caption"])
        print("PASS extracted sender: 12 blocked/stale scenarios, text, attachment-only, attachment+text")
        let race = SurfaceProbe()
        race.attachments.isEmpty=false; race.invoke("double"); race.invoke("double"); await race.settle()
        precondition(race.attachments.staged == ["double"] && race.vm.didSend.isEmpty)
        race.invoke("separate"); await race.settle()
        precondition(race.vm.didSend == ["separate"])
        for action in 0..<4 {
            let v=SurfaceProbe()
            v.attachments.isEmpty=(action==2)
            v.invoke("caption")
            switch action {
            case 0: v.attachments.isEmpty=true
            case 1: v.attachments.isEmpty=false
            case 2: v.attachments.isEmpty=false
            default: v.vm.chatDraft="changed"
            }
            await v.settle()
            precondition(v.attachments.staged.isEmpty && v.vm.didSend.isEmpty)
        }
        print("PASS double submit, lock release, removed/changed/added attachment and edited draft")
        for action in 0..<4 {
            let v=SurfaceProbe()
            v.attachments.isEmpty = false
            v.attachments.interrupt = { vm, attachments in
                switch action {
                case 0: attachments.isEmpty = true    // caption must not fall through
                case 1: attachments.isEmpty = false   // new photo arrived
                case 2: vm.documentEpoch = UUID()    // switched projects
                default: vm.chatDraft = "replacement"
                }
            }
            v.invoke("do not dispatch")
            await v.settle()
            precondition(v.attachments.staged.isEmpty && v.vm.didSend.isEmpty)
        }
        print("PASS four changes while waiting for the importer")
        // The style action must not run on a different model after yielding
        // or convey any permission to upload frames for review.
        for i in 0..<5 {
            let v=SurfaceProbe()
            v.vm.effectivePlannerKind = .cloud
            v.vm.chatDraft="styled story"
            v.styled(v.vm.chatDraft)
            switch i {
            case 1: v.vm.filmConfigurationID=UUID()
            case 2: v.scenePhase = .background
            case 3: v.vm.effectivePlannerKind = .builtin
            case 4: v.attachments.isEmpty=false
            default: break
            }
            await v.settle()
            precondition(v.vm.didSend == (i==0 ? ["styled story"] : []))
        }
        print("PASS styled story submission and four stale configuration guards")
        let beforeStart=SurfaceProbe()
        beforeStart.vm.chatDraft = "untouched"
        beforeStart.invoke("untouched")
        beforeStart.cancel()
        await beforeStart.settle()
        precondition(beforeStart.vm.didSend.isEmpty && beforeStart.vm.chatDraft == "untouched")
        let inFlight=SurfaceProbe()
        inFlight.vm.chatDraft = "draft again"
        inFlight.vm.slowReply = true
        inFlight.invoke("draft again")
        while !inFlight.vm.didStart { await Task.yield() }
        inFlight.cancel()
        inFlight.invoke("competing request")
        await inFlight.settle()
        precondition(inFlight.vm.didSend.isEmpty && inFlight.vm.chatDraft == "draft again")
        print("PASS cancel before and during planning, restore draft and keep single-flight lock (27 sender cases total)")
        for i in 0..<12 {
            let v=SurfaceProbe(), id=UUID()
            v.vm.approvedID=id
            v.vm.chatDraft="same text"
            v.attachments.isEmpty=(i != 1 && i != 8 && i != 9)
            v.vm.approvedBasket=v.attachments.filmBasketID
            v.retry(id);v.retry(id)
            switch i {
            case 2: v.scenePhase = .background
            case 3: v.vm.approvedID=UUID()
            case 4: v.vm.documentEpoch=UUID()
            case 5: v.vm.chatDraft="edited"
            case 6: v.vm.isRecording=true
            case 7: v.attachments.isEmpty=false
            case 8: v.attachments.isEmpty=true
            case 9: v.vm.approvedBasket=UUID()
            case 10: v.cancel()
            case 11: v.vm.activeChatSessionID = UUID()
            default: break
            }
            await v.settle()
            precondition(v.vm.didSend.isEmpty && v.attachments.staged.isEmpty)
            precondition(v.vm.retries == (i == 0 ? [id] : []))
            precondition(v.attachments.retries == (i == 1 ? [id] : []))
            precondition(v.receiptVisible)
        }
        print("PASS 12 explicit continuation cases: text, attachment, double tap, stale token, background, edit and cancellation")
    }
}
'''


with tempfile.TemporaryDirectory(prefix="animuse-ui-") as folder:
    source = Path(folder) / "Harness.swift"
    binary = Path(folder) / "probe"
    source.write_text(probe)
    subprocess.run([os.environ.get("SWIFTC", "swiftc"), "-parse-as-library", "-module-cache-path", str(Path(folder) / "modules"),
                    str(source), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
