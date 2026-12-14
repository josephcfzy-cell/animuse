import XCTest
@testable import Animuse

/// Exercise the actual iOS decoders and GPU. No provider, subscription or
/// prepopulated project is required. PhotosPicker itself needs a UI pass.
final class ChatAttachmentAcceptanceTests: XCTestCase {
    @MainActor
    func testDraftOwnsPickedMediaBeforeRemovalAndUndo() async throws {
        let fs = FileManager.default
        let folder = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fs.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fs.removeItem(at:folder) }

        var options = ExportOptions()
        options.fps = 24; options.includeAudio = false
        let movie = try await Exporter().export(project:AcceptanceFixture.scene(),options:options,workingDirectory:folder) { _ in }
        let image = folder.appendingPathComponent("private-actor.png")
        let pixels = [UInt8](repeating:255,count:20*14*4)
        let bytes = try SequencePNG.encodeStraight(pixels,width:20,height:14,color:.linearSRGB)
        try bytes.write(to:image)

        let vm = AppModel()
        var source = Project(name:"Local media")
        source.canvasWidth = 640; source.canvasHeight = 360; source.fps = 24; source.duration = 2
        vm.project = source; vm.scrub(to:0)
        let draft = ChatAttachmentDraft()
        draft.files([image,movie.url],sequence:false,epoch:vm.documentEpoch,vm:vm)
        for _ in 0..<1000 where draft.isBusy { try await Task.sleep(nanoseconds:10_000_000) }
        XCTAssertFalse(draft.isBusy)
        XCTAssertEqual(draft.items.map(\.kind),[.photo,.movie])
        XCTAssertEqual(vm.project,source)

        // The picker/provider may revoke these URLs before Send.
        try fs.removeItem(at:image)
        try fs.removeItem(at:movie.url)
        let handled = await draft.submit("",to:vm)
        XCTAssertTrue(handled)
        XCTAssertTrue(draft.isEmpty)
        let project = vm.project
        let roots = project.layers.filter { $0.parentID == nil }
        XCTAssertEqual(roots.count,2)
        XCTAssertTrue(roots.contains { $0.kind == .image && $0.externalMedia != nil })
        let background = try XCTUnwrap(roots.first(where:{ $0.kind == .switchLayer }))
        XCTAssertGreaterThan(background.childIDs.count,8)
        XCTAssertTrue(vm.chatMessages.allSatisfy{ !$0.text.contains("private-actor") && !$0.text.contains(folder.path) })
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project:project)
        let a = try XCTUnwrap(gpu.renderBGRA(project:project,time:0,width:640,height:360))
        let b = try XCTUnwrap(gpu.renderBGRA(project:project,time:0.75,width:640,height:360))
        XCTAssertFalse(a.elementsEqual(b))
        vm.undo(); XCTAssertEqual(vm.project,source)
        vm.redo(); XCTAssertEqual(vm.project,project)
    }

    @MainActor
    func testStagedAudioFailureAndCancellationNeverTouchOriginal() async throws {
        let fs = FileManager.default
        let folder = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fs.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fs.removeItem(at:folder) }
        let original = folder.appendingPathComponent("private-voice.wav")
        try AcceptanceFixture.writeCues(original)
        let originalBytes = try Data(contentsOf:original)
        let basket = try ChatAttachment.read([original],sequence:false,remaining:MediaIdentity.byteLimit,available:6)
        let stage = try await ChatAttachmentImporter.apple.stage(
            basket,project:Project(),time:0,filmSeconds:6,audioDirectory:ProjectStore.audioDirectory)
        let master = try XCTUnwrap(stage.project.audio)
        let clip = try XCTUnwrap(stage.project.audioArrangement?.fileClips.first)
        let copies = [master.fileName,clip.source.fileName].map { ProjectStore.audioDirectory.appendingPathComponent($0) }
        XCTAssertTrue(copies.allSatisfy { fs.fileExists(atPath:$0.path) })
        stage.finish(false)
        XCTAssertTrue(copies.allSatisfy { !fs.fileExists(atPath:$0.path) })
        XCTAssertEqual(try Data(contentsOf:original),originalBytes)
    }
}
