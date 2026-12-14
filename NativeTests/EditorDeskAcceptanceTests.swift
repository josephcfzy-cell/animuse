import XCTest
@testable import Animuse

final class EditorDeskAcceptanceTests: XCTestCase {
    @MainActor func testCustomBindingDrivesPlayheadAndLayout() throws {
        let vm = AppModel()
        vm.pause(); vm.showAdvanced = true
        vm.project = Project()
        vm.project.duration = 3
        var bone = Bone(name:"表演",head:.zero,length:32)
        bone.anim.rotation.keys = [0.12,0.126].map { Keyframe(time:$0,value:3,easing:.linear) }
        bone.anim.rotation.keys[1].editorialLabel = .violet
        vm.project.bones = [bone]
        vm.scrub(to:0.12)
        let original = vm.project, chord = EditorDesk.Chord("r",shift:true)
        // Exercise the application dispatcher without storing over the user's own workspace.
        var draft = EditorDesk.Snapshot()
        try draft.active.set(.nextColor,to:chord)
        draft.active.layout.colorJump = .violet
        draft.active.layout.dock = .left
        draft.active.layout.panel = .layers
        try draft.save("表演")
        let tx = try EditorDesk.prepare(.draft(draft),in:.init(),live:.init())
        let name = "Animuse.Native.EditorDesk." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:name))
        defer { defaults.removePersistentDomain(forName:name) }
        let store = EditorDesk.Store(defaults)
        vm.deskBook = try store.commit(tx,live:.init())
        vm.deskLayout = vm.deskBook.current.active.layout
        XCTAssertEqual(vm.deskLayout.resolved(width:1080,height:720),.left)
        XCTAssertEqual(vm.deskLayout.resolved(width:375,height:600),.bottom)
        XCTAssertThrowsError(try store.commit(tx,live:.init()))
        vm.runDeskChord(chord,expecting:.nextColor,typing:true)
        XCTAssertEqual(vm.currentTime,0.12,accuracy:1e-8)
        vm.runDeskChord(chord,expecting:.nextColor)
        XCTAssertEqual(vm.currentTime,0.126,accuracy:1e-8)
        XCTAssertEqual(vm.project,original)
        XCTAssertEqual(try store.load(),vm.deskBook)
    }
}
