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

@propertyWrapper final class Box<T> {
    var wrappedValue:T
    init(wrappedValue:T) { self.wrappedValue=wrappedValue }
}
@MainActor
final class Controller {
    var chatBusy = false, isPlanning = false, isRecording = false, inputActive = false
    var pendingStudioReview: UUID?, pendingStudioHandoff: UUID?
    var documentEpoch = UUID()
    var chatDraft = ""
    var didSend: [String] = []
    var slowReply=false, didStart=false
    var filmAgent = FilmState()
    var deskLayout = Desk()
    var panelHeight:Double = 300
    struct FilmState {var isRunning = false}
    struct Desk {var width=345}
    func sendChat(_ text: String) async {
        chatDraft=""; didStart=true
        if slowReply { try? await Task.sleep(nanoseconds:2_000_000_000) }
        if !Task.isCancelled { didSend.append(text) }
    }
}
@MainActor
final class Attachments {
    struct Item { let id = UUID() }
    var items = [Item]()
    var isEmpty: Bool {
        get {items.isEmpty}
        set {items = newValue ? [] : [Item()]}
    }
    var isBusy=false,isPresenting=false, stopSubmission=false
    var staged: [String] = []
    var interrupt: ((Controller, Attachments) -> Void)?
    func submit(_ raw:String,to vm: Controller) async -> Bool {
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
struct SurfaceProbe {
    let vm = Controller(), attachments = Attachments()
    @Box var submitting = false
    @Box var submission: Task<Void, Never>? = nil
    @Box var inputFocused = true
    @Box var receiptVisible = true
    func cancelVoice() {}
'''
probe+=p[p.index('    private var sending: Bool'):p.index('    private var workspace:')]
probe+=p[p.index('    private func sendFromComposer'):p.index('    private func toggleVoice()')]
probe+=r'''
    func invoke(_ text:String){sendFromComposer(text)}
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
            v.attachments.isEmpty = action != 0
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
