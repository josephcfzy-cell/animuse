import XCTest
import Combine
import UIKit
@preconcurrency import AVFoundation
@testable import Animuse

/// Apple-only acceptance. Run on a dedicated simulator/device test container,
/// not in a user's document library. No API key, microphone, Photos or network.
final class FilmAgentAcceptanceTests: XCTestCase {
    @MainActor
    func testSendChatCreatesEditableFilmAndDecodedMovie() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library with cloud synchronization off")
        vm.plannerKind = .builtin
        let priorID = try XCTUnwrap(vm.docID)
        let priorProject = vm.project
        var previews = Set<Data>()
        var fractions: [Double] = []
        let observer = vm.$filmAgent.sink { state in
            if state.isRunning, let bytes = state.preview { previews.insert(bytes) }
            if let value = state.progress { fractions.append(value) }
        }
        defer { observer.cancel(); vm.pause() }
        await vm.sendChat("做一段 6 秒动画，小狐狸在森林里侧身走向一颗星星")
        vm.pause()
        let savedID = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(savedID,priorID)
        XCTAssertFalse(vm.chatBusy)
        XCTAssertFalse(vm.filmAgent.isRunning)
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertNil(vm.filmAgent.preview)
        XCTAssertGreaterThanOrEqual(previews.count,8)
        XCTAssertTrue(previews.allSatisfy { UIImage(data:$0)?.size == CGSize(width:640,height:360) })
        XCTAssertEqual(fractions,fractions.sorted())
        XCTAssertEqual(vm.filmAgent.progress,1)
        XCTAssertEqual(vm.project.markers?.count,4)
        XCTAssertTrue(vm.project.layers.contains { $0.name == "小狐狸 · 近腿" })
        XCTAssertTrue(vm.project.audioArrangement?.isPublished(in:vm.project) == true)
        let reloaded = try ProjectStore.library.open(id:savedID).0
        XCTAssertEqual(vm.project,reloaded)
        let url = try XCTUnwrap(vm.filmAgent.outputURL)
        XCTAssertEqual(url,vm.exportResult)
        let film = AVURLAsset(url:url)
        let videos = try await film.loadTracks(withMediaType:.video)
        let audio = try await film.loadTracks(withMediaType:.audio)
        let duration = try await film.load(.duration)
        XCTAssertEqual(videos.count,1)
        XCTAssertEqual(audio.count,1)
        XCTAssertEqual(duration.seconds,6,accuracy:0.10)
        let generator = AVAssetImageGenerator(asset:film)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let first = try await generator.image(at:.zero).image
        let later = try await generator.image(at:CMTime(value:72,timescale:24)).image
        XCTAssertEqual(first.width,1920)
        XCTAssertEqual(first.height,1080)
        let openingPNG = try XCTUnwrap(UIImage(cgImage:first).pngData())
        let laterPNG = try XCTUnwrap(UIImage(cgImage:later).pngData())
        XCTAssertNotEqual(openingPNG,laterPNG)

        vm.openDocument(id:priorID)
        XCTAssertEqual(vm.docID,priorID)
        XCTAssertEqual(vm.project,priorProject)
        XCTAssertNil(vm.filmAgent.outputURL)
        if savedID != priorID, vm.docID == priorID { vm.deleteDocument(id:savedID) }
    }

    @MainActor
    func testCancelAtFirstRealPreviewPreservesOriginal() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        vm.plannerKind = .builtin
        let priorID = vm.docID, prior = vm.project
        var sawImage = false
        let observer = vm.$filmAgent.sink { state in
            guard state.preview != nil, !sawImage else { return }
            sawImage = true
            Task { @MainActor in vm.cancelFilmAgent() }
        }
        defer { observer.cancel(); vm.pause() }
        let prompt = "做一段 6 秒动画，小狐狸在森林里侧身走向一颗星星"
        await vm.runConversationFilm(.init(brief:prompt),assets:.init(previewOnly:true))
        XCTAssertTrue(sawImage)
        XCTAssertEqual(vm.docID,priorID)
        XCTAssertEqual(vm.project,prior)
        XCTAssertTrue(vm.filmAgent.failure?.contains("已停止") == true)
        XCTAssertNil(vm.exportTask)
        XCTAssertNil(vm.filmAgent.outputURL)
        XCTAssertFalse(vm.filmAgent.isRunning)
    }

    @MainActor
    func testExplicitOfflineConflictCannotSpendOrStripPrivacyOnRetry() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        vm.plannerKind = .builtin
        let prior = vm.project, priorID = vm.docID
        var reviews = 0
        let observer = vm.$filmAgent.sink { state in
            guard let question = state.voiceReview else { return }
            reviews += 1
            // Fail closed even if this path unexpectedly asks for consent.
            Task { @MainActor in vm.answerFilmVoice(question.id, approved:false) }
        }
        defer { observer.cancel(); vm.pause() }
        await vm.sendChat("只用本机，做一段 6 秒小狐狸动画，小米旁白：「我来了。」")
        XCTAssertEqual(reviews,0)
        XCTAssertEqual(vm.project,prior)
        XCTAssertEqual(vm.docID,priorID)
        XCTAssertNil(vm.filmAgent.outputURL)
        XCTAssertNil(vm.filmAgent.voiceReview)
        XCTAssertFalse(vm.chatBusy)
        XCTAssertTrue(vm.filmAgent.failure?.contains("离线") == true)
        XCTAssertTrue(DirectorRequest.requestsLocalOnly(vm.chatDraft))
    }
}
