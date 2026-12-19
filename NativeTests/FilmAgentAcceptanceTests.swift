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
    func testDialogueFirstKeepsEditableMixBusesThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        try XCTSkipIf(AVSpeechSynthesisVoice(language:"zh-CN") == nil, "Install a Chinese system voice")
        let prior = try XCTUnwrap(vm.docID), planner = vm.plannerKind
        defer {
            vm.pause()
            vm.plannerKind = planner
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .builtin
        await vm.sendChat("仅本机，Agent：剧情成片：12秒，对白优先混音，【雨夜街道】固定机位小狐狸挥手，小兔点头。小狐狸问：“我们去看花灯吗？”小兔反应特写。小兔说：“我也想去看花灯。”固定机位两人鞠躬。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure, vm.filmAgent.failure ?? "")
        XCTAssertTrue(vm.filmAgent.steps.contains { $0.contains("对白优先混音 ·") })
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(id,prior)
        let reopened = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(reopened,vm.project)
        let mix = try XCTUnwrap(reopened.audioArrangement)
        XCTAssertTrue(mix.isPublished(in:reopened))
        XCTAssertEqual(mix.busList.map(\.name),["对白","配乐","环境"])
        XCTAssertEqual(mix.fileClips.count,2)
        XCTAssertTrue(mix.fileClips.allSatisfy { $0.busID == mix.bus(slot:1)?.id })
        XCTAssertNil(mix.bus(slot:1)?.automation)
        XCTAssertEqual(mix.bus(slot:2)?.automation?.gain.map(\.value).min(),0.48)
        XCTAssertEqual(mix.bus(slot:3)?.automation?.gain.map(\.value).min(),0.75)
        XCTAssertTrue(mix.clips.filter { $0.score != nil }.allSatisfy { $0.score?.duck == 0 })
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let sound = try await movie.loadTracks(withMediaType:.audio)
        XCTAssertEqual(sound.count,1)
    }

    @MainActor
    func testDialogueLeadKeepsEditableStemsAndReactionThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        try XCTSkipIf(AVSpeechSynthesisVoice(language:"zh-CN") == nil, "Install a Chinese system voice")
        let prior = try XCTUnwrap(vm.docID), planner = vm.plannerKind
        defer {
            vm.pause()
            vm.plannerKind = planner
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .builtin
        await vm.sendChat("仅本机，Agent：剧情成片：12秒，【暮色竹林】固定机位小狐狸挥手，小兔点头。小兔反应特写。对白提前8帧，小狐狸问：“花灯已经亮起来了吗？”小狐狸反应特写。对白提前8帧，小兔说：“我看见那盏灯了！”固定机位两人鞠躬。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertEqual(vm.filmAgent.steps.filter { $0.contains("先听声") }.count,2)
        XCTAssertFalse(vm.filmAgent.steps.contains { $0.contains("调整为全景") })
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(id,prior)
        let p = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(vm.project,p)
        let stems = try XCTUnwrap(p.audioArrangement?.fileClips)
        let markers = p.markersList.map(\.time)
        XCTAssertEqual(stems.count,2)
        XCTAssertEqual(markers.count,6)
        guard stems.count == 2, markers.count == 6 else { return }
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let grab = AVAssetImageGenerator(asset:movie)
        grab.requestedTimeToleranceBefore = .zero
        grab.requestedTimeToleranceAfter = .zero
        for (i,shot) in [2,4].enumerated() {
            let cut = markers[shot]
            XCTAssertEqual(stems[i].start,cut-8.0/24,accuracy:1e-7)
            XCTAssertGreaterThan(stems[i].start+stems[i].length,cut)
            XCTAssertTrue(stems[i].source.displayName.hasSuffix("镜\(shot+1)"))
            XCTAssertGreaterThan(p.camera.zoom.value(at:cut-1.0/24),1.8)
            let frame = Int64((cut*24).rounded())
            let listener = try await grab.image(at:CMTime(value:frame-1,timescale:24)).image
            let speaker = try await grab.image(at:CMTime(value:frame,timescale:24)).image
            XCTAssertNotEqual(UIImage(cgImage:listener).pngData(),UIImage(cgImage:speaker).pngData())
        }
    }

    @MainActor
    func testDialogueTailKeepsEditableStemsAndReactionThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        try XCTSkipIf(AVSpeechSynthesisVoice(language:"zh-CN") == nil, "Install a Chinese system voice")
        let prior = try XCTUnwrap(vm.docID), planner = vm.plannerKind
        defer {
            vm.pause()
            vm.plannerKind = planner
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .builtin
        await vm.sendChat("仅本机，Agent：剧情成片：12秒，【暮色竹林】固定机位小狐狸挥手，小兔点头。对白延续8帧，小狐狸问：“你听见了吗”。小兔反应特写。对白延续8帧，小兔说：“我也听见了”。小狐狸反应特写。固定机位两人鞠躬。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertEqual(vm.filmAgent.steps.filter { $0.contains("切到听者") }.count,2)
        XCTAssertFalse(vm.filmAgent.steps.contains { $0.contains("调整为全景") })
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(id,prior)
        let p = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(vm.project,p)
        let stems = try XCTUnwrap(p.audioArrangement?.fileClips)
        let markers = p.markersList.map(\.time)
        XCTAssertEqual(stems.count,2)
        XCTAssertEqual(markers.count,6)
        guard stems.count == 2, markers.count == 6 else { return }
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let grab = AVAssetImageGenerator(asset:movie)
        grab.requestedTimeToleranceBefore = .zero
        grab.requestedTimeToleranceAfter = .zero
        for (i,shot) in [1,3].enumerated() {
            let cut = markers[shot+1]
            XCTAssertLessThan(stems[i].start,cut)
            XCTAssertGreaterThanOrEqual(stems[i].start,markers[shot])
            XCTAssertEqual(stems[i].start+stems[i].length,cut+8.0/24,accuracy:1e-7)
            XCTAssertTrue(stems[i].source.displayName.hasSuffix("镜\(shot+1)"))
            XCTAssertGreaterThan(p.camera.zoom.value(at:cut),1.8)
            let frame = Int64((cut*24).rounded())
            let speaker = try await grab.image(at:CMTime(value:frame-1,timescale:24)).image
            let listener = try await grab.image(at:CMTime(value:frame,timescale:24)).image
            XCTAssertNotEqual(UIImage(cgImage:speaker).pngData(),UIImage(cgImage:listener).pngData())
        }
    }

    @MainActor
    func testCoordinatedSideWalkThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        let prior = try XCTUnwrap(vm.docID), planner = vm.plannerKind
        defer {
            vm.pause()
            vm.plannerKind = planner
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .builtin
        await vm.sendChat("仅本机，Agent：剧情成片：10秒，【暮色竹林】固定机位小狐狸点头，小兔向左侧身走。固定机位小兔继续向左侧身走。固定机位小狐狸和小兔一起向右侧身走。双人行走接切，小狐狸和小兔继续一起向右侧身走，镜头横移。固定机位两人鞠躬。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(prior,id)
        let p = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(p,vm.project)
        XCTAssertEqual(p.markersList.map { Int(($0.time*24).rounded()) },[0,51,102,153,204])
        let names = ["小狐狸","小兔"]
        let b = p.frameClock.seconds(153), a = p.frameClock.seconds(152)
        let old = Pose(project:p,time:a), next = Pose(project:p,time:b)
        var rootX = [Double]()
        for (i,name) in names.enumerated() {
            let root = try XCTUnwrap(p.layers.first { $0.name == name })
            let face = try XCTUnwrap(p.layers.first { $0.name == name+" · 头" })
            let m = try XCTUnwrap(next.layerTransform[face.id])
            let orientation:Double = i == 0 ? 1 : -1
            XCTAssertGreaterThan(m.apply(Vec2(142*orientation,-359)).x-m.apply(Vec2(57*orientation,-389)).x,65)
            XCTAssertGreaterThan(root.anim.x.value(at:b)-root.anim.x.value(at:a),3.5)
            rootX.append(root.anim.x.value(at:b))
            var contacts = 0
            for part in ["近腿","远腿"] {
                let foot = try XCTUnwrap(p.layers.first { $0.name == name+" · "+part })
                let sole = Vec2(foot.bounds.center.x,foot.bounds.maxY)
                let before = try XCTUnwrap(old.layerTransform[foot.id]).apply(sole)
                let after = try XCTUnwrap(next.layerTransform[foot.id]).apply(sole)
                let ground = 869.0+Double(i)*11
                if abs(before.y-ground) < 1e-6 && abs(after.y-ground) < 1e-6 {
                    XCTAssertLessThan(before.distance(to:after),1e-6)
                    contacts += 1
                }
            }
            XCTAssertGreaterThanOrEqual(contacts,1)
        }
        XCTAssertEqual(rootX[1]-rootX[0],672,accuracy:1e-6)
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let picture = try await movie.loadTracks(withMediaType:.video)
        XCTAssertEqual(picture.count,1)
    }

    @MainActor
    func testContinuousSideWalkThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        let prior = try XCTUnwrap(vm.docID), planner = vm.plannerKind
        defer {
            vm.pause()
            vm.plannerKind = planner
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .builtin
        await vm.sendChat("仅本机，Agent：剧情成片：8秒，【暮色竹林】固定机位小狐狸拿着星星向右侧身走，小兔点头。行走接切，小狐狸拿着星星继续向右侧身走，镜头横移。行走接切，固定机位小狐狸拿着星星继续向右侧身走。固定机位小兔挥手。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure, vm.filmAgent.failure ?? "")
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(prior,id)
        let p = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(p,vm.project)
        XCTAssertEqual(p.markersList.map { Int(($0.time*24).rounded()) },[0,39,96,153])
        let walker = try XCTUnwrap(p.layers.first { $0.name == "小狐狸" })
        let head = try XCTUnwrap(p.layers.first { $0.name == "小狐狸 · 头" })
        let feet = try ["近腿","远腿"].map { part in try XCTUnwrap(p.layers.first { $0.name == "小狐狸 · "+part }) }
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let grab = AVAssetImageGenerator(asset:movie)
        grab.requestedTimeToleranceBefore = .zero
        grab.requestedTimeToleranceAfter = .zero
        for cut in [39,96] {
            let a = p.frameClock.seconds(cut-1), b = p.frameClock.seconds(cut)
            let before = Pose(project:p,time:a), after = Pose(project:p,time:b)
            XCTAssertGreaterThan(walker.anim.x.value(at:b)-walker.anim.x.value(at:a),3.8)
            let face = try XCTUnwrap(after.layerTransform[head.id])
            XCTAssertGreaterThan(face.apply(Vec2(142,-359)).x-face.apply(Vec2(57,-389)).x,65)
            var contacts = 0
            for foot in feet {
                let mark = Vec2(foot.bounds.center.x,foot.bounds.maxY)
                let old = try XCTUnwrap(before.layerTransform[foot.id]).apply(mark)
                let new = try XCTUnwrap(after.layerTransform[foot.id]).apply(mark)
                if abs(old.y-869) < 1e-6 && abs(new.y-869) < 1e-6 {
                    XCTAssertLessThan(old.distance(to:new),1e-6)
                    contacts += 1
                }
            }
            XCTAssertGreaterThanOrEqual(contacts,1)
            let outgoing = try await grab.image(at:CMTime(value:Int64(cut-1),timescale:24)).image
            let incoming = try await grab.image(at:CMTime(value:Int64(cut),timescale:24)).image
            XCTAssertNotEqual(UIImage(cgImage:outgoing).pngData(),UIImage(cgImage:incoming).pngData())
        }
    }

    @MainActor
    func testActionMatchKeepsOneGestureAcrossACutThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        let prior = try XCTUnwrap(vm.docID), planner = vm.plannerKind
        defer {
            vm.pause()
            vm.plannerKind = planner
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .builtin
        await vm.sendChat("仅本机，Agent：剧情成片：8秒，【暮色竹林】固定机位小狐狸拿着星星向右走，小兔点头。固定机位小狐狸拿着星星挥手。动作接切【灯塔湾】，固定机位小狐狸拿着星星继续挥手。固定机位小兔点头。【暮色竹林】固定机位小狐狸拿着星星向左走。固定机位小兔挥手。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertTrue(vm.filmAgent.steps.contains("镜 2→3 · 小狐狸 · 挥手动作接切"))
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(id,prior)
        let p = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(vm.project,p)
        XCTAssertEqual(p.markersList.count,6)
        guard p.markersList.count == 6 else { return }
        let at = p.markersList[2].time
        let arm = try XCTUnwrap(p.layers.first { $0.name == "小狐狸 · 近臂" })
        XCTAssertLessThan(arm.anim.rotation.value(at:at-1.0/24),-75)
        XCTAssertLessThan(arm.anim.rotation.value(at:at),-75)
        let stars = p.layers.filter { $0.tags.contains("film-prop:star") }
        XCTAssertEqual(stars.count,1)
        let star = try XCTUnwrap(stars.first)
        let first = Pose(project:p,time:at-1.0/24), second = Pose(project:p,time:at)
        let old = try XCTUnwrap(first.layerTransform[star.id]).apply(star.pivot)
        let next = try XCTUnwrap(second.layerTransform[star.id]).apply(star.pivot)
        XCTAssertLessThan(old.distance(to:next),30)
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let grab = AVAssetImageGenerator(asset:movie)
        grab.requestedTimeToleranceBefore = .zero
        grab.requestedTimeToleranceAfter = .zero
        for time in [at-1.0/24,at] {
            let image = try await grab.image(at:CMTime(value:Int64((time*24).rounded()),timescale:24)).image
            XCTAssertEqual(image.width,1920)
            XCTAssertEqual(image.height,1080)
        }
    }

    @MainActor
    func testSceneRecallMatchesPreviousVisitThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        let prior = try XCTUnwrap(vm.docID), planner = vm.plannerKind
        defer {
            vm.pause()
            vm.plannerKind = planner
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .builtin
        await vm.sendChat("仅本机，Agent：剧情成片：8秒，【暮色竹林】固定机位小狐狸拿着星星向右走。固定机位小狐狸拿着星星向左走。【灯塔湾】固定机位小狐狸拿着星星向右走。固定机位小兔点头。切回【暮色竹林】，小狐狸拿着星星继续走。固定机位小狐狸转身向右走。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertTrue(vm.filmAgent.steps.contains("镜 5 · 接回镜 2 的场景站位、起始机位"))
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(id,prior)
        let p = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(vm.project,p)
        XCTAssertEqual(p.markersList.count,6)
        guard p.markersList.count == 6 else { return }
        let depart = p.markersList[2].time-1.0/24
        let cut = p.markersList[4].time
        let fox = try XCTUnwrap(p.layers.first{$0.name == "小狐狸"})
        let old = Pose(project:p,time:depart), recalled = Pose(project:p,time:cut)
        let oldMatrix = try XCTUnwrap(old.layerTransform[fox.id])
        let matched = try XCTUnwrap(recalled.layerTransform[fox.id])
        XCTAssertEqual(oldMatrix.apply(fox.pivot).x,matched.apply(fox.pivot).x,accuracy:1e-7)
        XCTAssertLessThan(fox.anim.scaleX.value(at:cut),0)
        XCTAssertGreaterThan(fox.anim.scaleX.value(at:cut-1.0/48),0)
        XCTAssertEqual(old.camera.center,recalled.camera.center)
        XCTAssertEqual(old.camera.zoom,recalled.camera.zoom)
        let video = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let grab = AVAssetImageGenerator(asset:video)
        grab.requestedTimeToleranceBefore = .zero
        grab.requestedTimeToleranceAfter = .zero
        for time in [depart,cut-1.0/24,cut] {
            let image = try await grab.image(at:CMTime(value:Int64((time*24).rounded()),timescale:24)).image
            XCTAssertEqual(image.width,1920)
            XCTAssertEqual(image.height,1080)
        }
    }

    @MainActor
    func testChatWalksLeftWhileWaving() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        vm.plannerKind = .builtin
        let prior = try XCTUnwrap(vm.docID)
        defer {
            vm.pause()
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        await vm.sendChat("只用本机，剧情成片：8秒，固定机位小狐狸向左走，挥手。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure)
        let result = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(result,prior)
        let saved = try ProjectStore.library.open(id:result).0
        XCTAssertEqual(saved,vm.project)
        let root = try XCTUnwrap(saved.layers.first{$0.name == "小狐狸"})
        let head = try XCTUnwrap(saved.layers.first{$0.name == "小狐狸 · 头"})
        let leg = try XCTUnwrap(saved.layers.first{$0.name == "小狐狸 · 近腿"})
        let arm = try XCTUnwrap(saved.layers.first{$0.name == "小狐狸 · 近臂"})
        XCTAssertLessThan(root.anim.x.value(at:7)-root.anim.x.value(at:0),-250)
        let mask = (1..<192).filter { frame in
            let t = Double(frame)/24
            return root.anim.x.value(at:t) < root.anim.x.value(at:t-1/24)-0.25 &&
                abs(leg.anim.rotation.value(at:t)) > 3 && abs(arm.anim.rotation.value(at:t)) > 45
        }
        XCTAssertGreaterThan(mask.count,10)
        let t = Double(try XCTUnwrap(mask.first))/24
        let pose = Pose(project:saved,time:t)
        let transform = try XCTUnwrap(pose.layerTransform[head.id])
        XCTAssertLessThan(transform.apply(Vec2(142,-359)).x,transform.apply(Vec2(57,-389)).x)
        let film = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let audio = try await film.loadTracks(withMediaType:.audio)
        XCTAssertEqual(audio.count,1)
        let generator = AVAssetImageGenerator(asset:film)
        let frame = try await generator.image(at:CMTime(seconds:t,preferredTimescale:24)).image
        XCTAssertEqual(frame.width,1920)
        XCTAssertEqual(frame.height,1080)
    }

    @MainActor
    func testCinematicHarborReturnsToTheSameEditableSet() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        vm.plannerKind = .builtin
        let prior = try XCTUnwrap(vm.docID)
        defer {
            vm.pause()
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        await vm.sendChat("仅本机，Agent：剧情成片：6秒，电影布景，【灯塔湾】小狐狸站在栈桥。小狐狸挥手。【森林】小狐狸点头。【灯塔湾】固定机位小狐狸鞠躬。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure)
        let result = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(result,prior)
        let p = try ProjectStore.library.open(id:result).0
        XCTAssertEqual(vm.project,p)
        let sets = p.layers.filter { $0.tags.contains("cinema-harbor") }
        XCTAssertEqual(sets.count,7)
        let ferry = try XCTUnwrap(sets.first { $0.tags.contains("harbor-ferry") })
        let markers = p.markersList
        guard markers.count == 4 else { return XCTFail("Expected four editable shot markers") }
        let forest = markers[2].time, returnToPier = markers[3].time
        XCTAssertTrue(Pose(project:p,time:0).isVisible(ferry))
        XCTAssertFalse(Pose(project:p,time:forest).isVisible(ferry))
        XCTAssertTrue(Pose(project:p,time:returnToPier).isVisible(ferry))
        XCTAssertLessThan(ferry.anim.x.value(at:returnToPier),ferry.anim.x.value(at:forest))
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let generator = AVAssetImageGenerator(asset:movie)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let away = try await generator.image(at:CMTime(seconds:forest+0.125,preferredTimescale:24)).image
        let returned = try await generator.image(at:CMTime(seconds:returnToPier+0.125,preferredTimescale:24)).image
        XCTAssertEqual(returned.width,1920)
        XCTAssertEqual(returned.height,1080)
        XCTAssertNotEqual(UIImage(cgImage:away).pngData(),UIImage(cgImage:returned).pngData())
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

        await vm.sendChat("仅本机，Agent：剧情成片：10秒，用小米 MiMo 配音，小狐狸挥手。小兔说：“先等一等。”小狐狸答：“我们再走。”")
        XCTAssertEqual(reviews,0)
        XCTAssertEqual(vm.project,prior)
        XCTAssertEqual(vm.docID,priorID)
        XCTAssertNil(vm.filmAgent.outputURL)
        XCTAssertNil(vm.filmAgent.voiceReview)
        XCTAssertFalse(vm.chatBusy)
        XCTAssertTrue(vm.filmAgent.failure?.contains("离线") == true)
        XCTAssertTrue(DirectorRequest.requestsLocalOnly(vm.chatDraft))
    }

    @MainActor
    private func assertMandarinCasting(_ vm:AppModel, speakers:Int) throws {
        let voices = AppModel.availableFilmVoices().filter { $0.language == .mandarin && !$0.family.isEmpty }
        let count = min(speakers,Set(voices.map(\.family)).count)
        XCTAssertGreaterThan(count,0)
        let summary = try XCTUnwrap(vm.filmAgent.steps.first { $0.hasPrefix("本机配音：普通话") })
        XCTAssertTrue(summary.contains("\(speakers) 个角色") && summary.contains("\(count) 种系统音色"))
        XCTAssertEqual(summary.contains("以音高区分"), count < speakers)
        XCTAssertTrue(vm.chatMessages.contains { $0.role == .assistant && $0.text.contains(summary) })
        let labels = vm.filmAgent.steps.compactMap { $0.components(separatedBy:"本机语音 · 普通话 · ").dropFirst().first }
        XCTAssertEqual(labels.count,speakers)
        XCTAssertEqual(Set(labels).count,speakers)
        XCTAssertEqual(labels.filter { $0.contains(" · 音高 ") }.count,speakers-count)
        XCTAssertTrue(labels.allSatisfy { label in
            voices.contains { label == $0.name || label.hasPrefix($0.name+" · 音高 ") }
        })
        XCTAssertNil(FilmVoiceCasting.current.get())
    }

    @MainActor
    func testExpressiveParagraphThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        try XCTSkipIf(AVSpeechSynthesisVoice(language:"zh-CN") == nil, "Install an offline Chinese system voice")
        let prior = try XCTUnwrap(vm.docID), planner = vm.plannerKind
        defer {
            vm.pause()
            vm.plannerKind = planner
            if let result = vm.docID, result != prior {
                vm.openDocument(id:prior)
                if vm.docID == prior { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .builtin
        await vm.sendChat("仅本机，Agent：剧情成片：12秒，对白不跨镜，【海边日落】小狐狸挥手。小兔点头。小狐狸担心地问：“迷路了？”【灯塔湾】小兔惊讶地回答：“看，灯亮了！”小狐狸微笑。")
        vm.pause()
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(id,prior)
        let p = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(p,vm.project)
        let shots = p.markersList.map(\.time)
        let clips = try XCTUnwrap(p.audioArrangement?.fileClips)
        XCTAssertEqual(shots.count,5)
        XCTAssertEqual(clips.map(\.source.displayName),["本机小狐狸台词 · 镜3","本机小兔台词 · 镜4"])
        XCTAssertTrue(vm.filmAgent.steps.contains("成片双声道已按原时间与工程混音对照。"), vm.filmAgent.steps.joined(separator:"；"))
        try assertMandarinCasting(vm,speakers:2)
        guard shots.count == 5, clips.count == 2 else { return }
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let audio = try await movie.loadTracks(withMediaType:.audio)
        XCTAssertEqual(audio.count,1)
        let grab = AVAssetImageGenerator(asset:movie)
        grab.requestedTimeToleranceBefore = .zero
        grab.requestedTimeToleranceAfter = .zero
        for (i,name) in ["小狐狸","小兔"].enumerated() {
            XCTAssertEqual(clips[i].start,shots[i+2],accuracy:0.0001)
            XCTAssertLessThanOrEqual(clips[i].start+clips[i].length,shots[i+3]+0.0001)
            let mouth = try XCTUnwrap(p.layers.first { $0.name == name+" · 口型" })
            let choices = [FilmSpeechTiming.Source.phones,.words,.energy]
            let receipts = vm.filmAgent.steps.filter { step in
                step.hasPrefix(name+"台词口型 · ") && choices.contains { step.hasSuffix($0.rawValue) }
            }
            XCTAssertEqual(receipts.count,1)
            let puckered = mouth.anim.switchIndex.keys.contains { $0.value == 4 }
            XCTAssertEqual(mouth.childIDs.count,puckered ? 5 : 4)
            if puckered {
                let id = try XCTUnwrap(mouth.childIDs.last)
                XCTAssertTrue(p.layer(id)?.tags.contains("film-rounded-vowel") == true)
                XCTAssertFalse(receipts.first?.hasSuffix(FilmSpeechTiming.Source.energy.rawValue) == true)
            }
            for child in mouth.childIDs {
                let cel = try XCTUnwrap(p.layer(child))
                let keys = try XCTUnwrap(cel.pointAnimation?.keys)
                XCTAssertTrue(cel.tags.contains("film-mouth-expression"))
                XCTAssertEqual(keys.map(\.time),shots)
                XCTAssertTrue(keys.allSatisfy(\.hold))
                XCTAssertEqual(Set(keys.map(\.positions)).count,2)
            }
            let open = try XCTUnwrap(mouth.anim.switchIndex.keys.first { $0.value > 0 })
            XCTAssertGreaterThanOrEqual(open.time,shots[i+2])
            XCTAssertLessThan(open.time,shots[i+3])
            let sample = try await grab.image(at:CMTime(seconds:open.time,preferredTimescale:24)).image
            XCTAssertEqual(sample.width,1920)
            XCTAssertEqual(sample.height,1080)
        }
    }

    @MainActor
    func testTimedDialogueThroughSendChat() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        try XCTSkipIf(AVSpeechSynthesisVoice(language:"zh-CN") == nil, "Install an offline Chinese system voice")
        let priorID = try XCTUnwrap(vm.docID), prior = vm.project
        let brief = "做一段 8 秒动画，小狐狸和小兔在月下相遇，不要配乐"
        let prompt = "离线：" + brief + "，0.5秒 小狐狸台词：“走吧。”；3秒 小兔台词：“等一下。”；5.5秒 旁白：“风来了。”"
        let safe = vm.plannerKind
        defer { vm.pause(); vm.plannerKind = safe }
        vm.plannerKind = .builtin
        await vm.sendChat("预演：" + prompt)
        XCTAssertEqual(vm.docID,priorID)
        XCTAssertEqual(vm.project,prior)
        XCTAssertNil(vm.chatDirector)
        XCTAssertNil(vm.filmAgent.failure)
        XCTAssertNil(vm.filmAgent.outputURL)
        XCTAssertNil(vm.filmAgent.voiceReview)

        await vm.sendChat(prompt)
        vm.pause()
        let id = try XCTUnwrap(vm.docID)
        defer {
            if id != priorID {
                vm.openDocument(id:priorID)
                if vm.docID == priorID { vm.deleteDocument(id:id) }
            }
        }
        XCTAssertNotEqual(id,priorID)
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertEqual(vm.project.duration,8)
        XCTAssertNil(vm.filmAgent.voiceReview)
        let original = try ProjectStore.library.open(id:id).0
        let stems = original.audioArrangement?.fileClips ?? []
        XCTAssertEqual(stems.map(\.start),[0.5,3,5.5])
        XCTAssertEqual(stems.map(\.source.displayName),["本机小狐狸台词","本机小兔台词","本机旁白"])
        try assertMandarinCasting(vm,speakers:3)
        let actors = original.layers.filter { $0.tags.contains("mouth") && $0.kind == .switchLayer }
        XCTAssertEqual(actors.count,2)
        let fox = try XCTUnwrap(actors.first { $0.name == "小狐狸 · 口型" })
        let rabbit = try XCTUnwrap(actors.first { $0.name == "小兔 · 口型" })
        XCTAssertTrue(fox.anim.switchIndex.keys.allSatisfy { $0.time >= 0.5 && $0.time <= 3 })
        XCTAssertTrue(rabbit.anim.switchIndex.keys.allSatisfy { $0.time >= 3 && $0.time <= 5.5 })
        XCTAssertTrue(fox.anim.switchIndex.keys.contains { $0.value > 0 })
        XCTAssertTrue(rabbit.anim.switchIndex.keys.contains { $0.value > 0 })
        let url = try XCTUnwrap(vm.filmAgent.outputURL)
        let output = AVURLAsset(url:url)
        let audio = try await output.loadTracks(withMediaType:.audio)
        let video = try await output.loadTracks(withMediaType:.video)
        let span = try await output.load(.duration)
        XCTAssertEqual(audio.count,1)
        XCTAssertEqual(video.count,1)
        XCTAssertEqual(span.seconds,8,accuracy:0.08)
    }
}

/// Local protocol only. Never use a live endpoint or a stored credential.
private final class DrawnDialogueProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var count = 0
    static var calls:Int { lock.withLock { count } }
    static func reset() { lock.withLock { count = 0 } }
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let n = Self.lock.withLock { Self.count += 1; return Self.count }
        guard (1...3).contains(n), let client, let url = request.url, url.host == "example.invalid",
              request.httpMethod == "POST", request.value(forHTTPHeaderField:"x-api-key") == "local-fixture" else {
            self.client?.urlProtocol(self,didFailWithError:URLError(.unsupportedURL))
            return
        }
        let board = url.path.contains("reverse-shot") ? ReverseShotFixture.board : DrawnVoiceFixture.board
        let content = n == 1 ? try! JSONEncoder().encode(board) :
            DrawnVoiceFixture.drawing(left:n == 3)
        let bytes = try! JSONSerialization.data(withJSONObject:[
            "content":[["type":"text","text":String(decoding:content,as:UTF8.self)]]])
        let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",
            headerFields:["Content-Length":String(bytes.count)])!
        client.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:bytes)
        client.urlProtocolDidFinishLoading(self)
    }
}

private final class InterruptedArtworkProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var count = 0
    static var calls:Int { lock.withLock { count } }
    static func reset() { lock.withLock { count = 0 } }
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let client, let url = request.url, url.host == "example.invalid", request.httpMethod == "POST",
              request.value(forHTTPHeaderField:"x-api-key") == "local-fixture" else {
            self.client?.urlProtocol(self,didFailWithError:URLError(.unsupportedURL))
            return
        }
        let n = Self.lock.withLock { Self.count += 1; return Self.count }
        guard n == 1 else {
            client.urlProtocol(self,didFailWithError:URLError(.timedOut))
            return
        }
        let board = """
        {"title":"纸灯","setting":"月夜山谷","cast":[{"name":"小狐","design":"铜铃"}],"shots":[
        {"beat":"出发","lens":"全景","moves":["前行"],"end":[30],"weight":2},
        {"beat":"回头","lens":"主角","moves":["回望"],"end":[42],"weight":2},
        {"beat":"到达","lens":"拉远","moves":["静候"],"end":[58],"weight":2}]}
        """
        let bytes = try! JSONSerialization.data(withJSONObject:["content":[["type":"text","text":board]]])
        let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",
                                       headerFields:["Content-Length":String(bytes.count)])!
        client.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client.urlProtocol(self,didLoad:bytes)
        client.urlProtocolDidFinishLoading(self)
    }
}

// Pure local parsing: no model, voice, export or document is touched.
extension FilmAgentAcceptanceTests {
    func testNovelEntryRequiresBoundedInstructionAndKeepsPostCreditsLocal() throws {
        let body = "“你来了。”林舟说。阿远点头。"
        for prefix in ["小说成片：","小说成片:","根据一段小说直出影视级精品视频：",
                       "根据这段小说生成视频：","将下面的小说改编为动画短片：",
                       "把下面的小说改编成动画短片：","把下面的小说改编成动画短片\n"] {
            let raw = prefix + body
            XCTAssertEqual(FilmAgentStory.storyBody(raw),body)
            XCTAssertTrue(DirectorRequest.routes(raw))
            XCTAssertEqual(DirectorRequest.agentFilmBrief("Agent："+raw),raw)
            XCTAssertTrue(FilmAgentStory.hasVoiceRequest(raw))
            let plan = try FilmAgentStory.VoicePlan.parse(raw)
            XCTAssertEqual(plan.cues.map(\.text),["你来了。"])
            XCTAssertEqual(plan.cues.map(\.actor),["林舟"])
            XCTAssertEqual(plan.speakingBeats,[0])
            XCTAssertEqual(plan.beatCount,2)
            XCTAssertFalse(plan.miMo)
            XCTAssertEqual(plan.story,"剧情成片：林舟开口。阿远点头。")
            XCTAssertFalse(plan.story.contains("你来了"))
        }
        // Bare prose, tutorials and storyboard requests never acquire a film route.
        for raw in [body,"夜色渐深，林舟推开门。","如何用小说成片："+body,
                    "教我把下面的小说改编成动画短片：的做法","请解释小说成片：","小说成片的写法",
                    "把下面的小说改编成动画分镜："+body,"根据一段小说直出影视级精品视频的分镜思路："+body] {
            XCTAssertNil(FilmAgentStory.storyBody(raw),raw)
            XCTAssertNil(DirectorRequest.agentFilmBrief("Agent："+raw),raw)
            XCTAssertFalse(DirectorRequest.routes(raw),raw)
        }
        XCTAssertEqual(FilmAgentStory.length(DirectorRequest(brief:"小说成片：45秒，林舟走来。林舟挥手。")),45)
    }

    func testNovelPostCreditDialogueIsNormalizedBeforeSplitting() throws {
        let plan = try FilmAgentStory.VoicePlan.parse(
            "小说成片：夜色渐深，林舟推开门。“谁？”阿远问。林舟笑了。「是我。」林舟说。")
        XCTAssertEqual(plan.cues.map(\.text),["谁？","是我。"])
        XCTAssertEqual(plan.cues.map(\.actor),["阿远","林舟"])
        XCTAssertEqual(plan.speakingBeats,[1,3])
        XCTAssertEqual(plan.beatCount,4)
        XCTAssertTrue(plan.story.contains("林舟笑了。"))
        XCTAssertFalse(plan.story.contains("谁？") || plan.story.contains("是我"))
        let acting = try FilmAgentStory.VoicePlan.parse("小说成片：“你来了。”林舟笑着问。")
        XCTAssertEqual(acting.cues.first?.text,"你来了。")
        XCTAssertEqual(acting.cues.first?.subject,"林舟笑着")
        // Words inside the quotes are the user's own line, never a paid directive.
        let quoted = try FilmAgentStory.VoicePlan.parse("小说成片：“用小米配音。”林舟说。")
        XCTAssertEqual(quoted.cues.first?.text,"用小米配音。")
        XCTAssertFalse(quoted.miMo)
    }

    func testTimedNovelPreservesDialogueAndClock() throws {
        let text = "小说成片（镜头帧数：36、60、48帧）：林舟停下。林舟说：“回家吧！”。「不要导出，用小米配音。」阿宁回答。"
        let plan = try FilmAgentStory.VoicePlan.parse(text)
        XCTAssertEqual(try FilmAgentStory.ShotTiming.parse(text)?.frames,[36,60,48])
        XCTAssertEqual(plan.speakingBeats,[1,2])
        XCTAssertEqual(plan.cues.map(\.actor),["林舟","阿宁"])
        XCTAssertEqual(plan.cues.map(\.text),["回家吧！","不要导出，用小米配音。"])
        XCTAssertFalse(plan.miMo)
        XCTAssertFalse(plan.story.contains("小米配音"))
    }

    func testNovelPostCreditRejectsAmbiguousOrUncreditedLines() throws {
        // Never join a credit to a neighbouring line, a pronoun or an action.
        for raw in ["小说成片：“你来了。”林舟说。“我来了。”",
                    "小说成片：“你来了。”“我来了。”林舟说。",
                    "小说成片：“你来了。”林舟问：“那就好。”",
                    "小说成片：“你来了。”他说。",
                    "小说成片：“你来了。”",
                    "小说成片：“你来了。”林舟说，转身离开。",
                    "小说成片：“你来了。”林舟说完转身离开。",
                    "小说成片：“他说“快走”了。”林舟说。"] {
            XCTAssertThrowsError(try FilmAgentStory.VoicePlan.parse(raw),raw)
        }
        // The trailing credit is a novel-entry convenience only.
        for raw in ["剧情成片：小兔走来。“你来了。”小兔说。",
                    "根据以下剧情生成视频：小兔走来。“你来了。”小兔说。"] {
            XCTAssertThrowsError(try FilmAgentStory.VoicePlan.parse(raw),raw)
        }
    }
}

extension FilmAgentAcceptanceTests {
    @MainActor
    func testShotReverseShotUsesNamedSpeakerAndEstablishesAxis() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        try XCTSkipIf(AVSpeechSynthesisVoice(language:"en-US") == nil, "Install an offline English system voice")
        let original = try XCTUnwrap(vm.docID)
        defer {
            vm.pause()
            if let result = vm.docID, result != original {
                vm.openDocument(id:original)
                if vm.docID == original { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL = "https://example.invalid/reverse-shot"
        vm.cloudAPIKey = "local-fixture"
        vm.cloudModel = "glm-5.4"
        vm.cloudModelLimits["glm-5.4"] = 64000
        DrawnDialogueProtocol.reset()
        let brief = try XCTUnwrap(DirectorRequest.agentFilmBrief(ReverseShotFixture.prompt))
        await vm.runConversationFilm(.init(brief:brief),protocolClass:DrawnDialogueProtocol.self)
        vm.pause()
        XCTAssertEqual(DrawnDialogueProtocol.calls,3)
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        XCTAssertTrue(vm.filmAgent.steps.contains { $0.contains("镜 2、3、4") && $0.contains("正反打") })
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(id,original)
        let p = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(p,vm.project)
        let cuts = p.markersList.map(\.time)+[p.duration]
        guard cuts.count == 6 else { return XCTFail("Expected five editable shots") }
        XCTAssertEqual(p.camera.zoom.value(at:cuts[0]),1)
        XCTAssertEqual(p.camera.zoom.value(at:cuts[4]),1)
        let movie = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let video = AVAssetImageGenerator(asset:movie)
        video.requestedTimeToleranceBefore = .zero
        video.requestedTimeToleranceAfter = .zero
        for k in 1...3 {
            let t = cuts[k]+3/24
            let pose = Pose(project:p,time:t)
            let name = ReverseShotFixture.board.cast[(k-1)%2].name
            let eye = try XCTUnwrap(p.layers.first { $0.name == name+" · 眼神" })
            let point = try XCTUnwrap(pose.layerTransform[eye.id]).apply(eye.bounds.center)
            let xy = Vec2(960,540)+(point-pose.camera.center)*pose.camera.zoom
            XCTAssertGreaterThanOrEqual(pose.camera.zoom,1.8)
            XCTAssertEqual(xy.x,k == 2 ? 1274 : 646,accuracy:54)
            XCTAssertEqual(xy.y,398,accuracy:32)
            let image = try await video.image(at:CMTime(seconds:t,preferredTimescale:24)).image
            XCTAssertEqual(image.width,1920)
            XCTAssertEqual(image.height,1080)
        }

        // Edit the actual installed film, not a synthetic camera or the
        // previously exported movie. The local edit must not call a model.
        vm.plannerKind = .builtin
        await vm.sendChat("把第2镜改成缓慢推近12%")
        let review = try XCTUnwrap(vm.pendingStudioReview)
        let last = p.frameClock.seconds(Int((cuts[2]*p.frameRate).rounded())-1)
        XCTAssertEqual(review.initialTime,last)
        XCTAssertEqual(vm.project,p)
        vm.finishStudioReview(review,apply:true)
        let q = vm.project
        var onlyCamera = p
        onlyCamera.camera = q.camera
        XCTAssertEqual(q,onlyCamera)
        XCTAssertEqual(q.camera.zoom.value(at:last),p.camera.zoom.value(at:cuts[1])*1.12,accuracy:1e-8)
        let frames = try XCTUnwrap(p.frameClock.count(seconds:p.duration))
        for frame in 0..<frames {
            let t = p.frameClock.seconds(frame)
            if t <= cuts[1] || t >= cuts[2] {
                let old = Pose(project:p,time:t).camera, new = Pose(project:q,time:t).camera
                XCTAssertEqual(old.center,new.center)
                XCTAssertEqual(old.zoom,new.zoom)
            }
        }
        XCTAssertEqual(DrawnDialogueProtocol.calls,3)
        vm.undo()
        XCTAssertEqual(vm.project,p)
    }

    @MainActor
    func testDrawnDialogueRestoresInkAndExpressiveCels() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        try XCTSkipIf(AVSpeechSynthesisVoice(language:"en-US") == nil, "Install an offline English system voice")
        let original = try XCTUnwrap(vm.docID)
        defer {
            vm.pause()
            if let result = vm.docID, result != original {
                vm.openDocument(id:original)
                if vm.docID == original { vm.deleteDocument(id:result) }
            }
        }
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL = "https://example.invalid/drawn-dialogue"
        vm.cloudAPIKey = "local-fixture"
        vm.cloudModel = "glm-5.4"
        vm.cloudModelLimits["glm-5.4"] = 64000
        DrawnDialogueProtocol.reset()
        let brief = try XCTUnwrap(DirectorRequest.agentFilmBrief(DrawnVoiceFixture.prompt))
        await vm.runConversationFilm(.init(brief:brief),protocolClass:DrawnDialogueProtocol.self)
        vm.pause()
        XCTAssertEqual(DrawnDialogueProtocol.calls,3)
        XCTAssertNil(vm.filmAgent.failure,vm.filmAgent.failure ?? "")
        let id = try XCTUnwrap(vm.docID)
        XCTAssertNotEqual(id,original)
        let saved = try ProjectStore.library.open(id:id).0
        XCTAssertEqual(saved,vm.project)
        XCTAssertEqual(saved.audioArrangement?.fileClips.count,4)
        let film = AVURLAsset(url:try XCTUnwrap(vm.filmAgent.outputURL))
        let audio = try await film.loadTracks(withMediaType:.audio)
        XCTAssertEqual(audio.count,1)
        let grab = AVAssetImageGenerator(asset:film)
        grab.requestedTimeToleranceBefore = .zero; grab.requestedTimeToleranceAfter = .zero
        let markers = saved.markersList.map(\.time)
        XCTAssertEqual(markers.count,6)
        for (i,name) in DrawnVoiceFixture.cast.enumerated() {
            let face = try XCTUnwrap(saved.layers.first { $0.name == name+" · 面部" })
            let parts = face.childIDs.compactMap { saved.layer($0) }
            let originalArt = try JSONDecoder().decode(DirectorDrawing.Speaking.self,
                from:DrawnVoiceFixture.drawing(left:i == 1)).checked()
            let head = try XCTUnwrap(originalArt.parts.first { $0.joint == "头" })
            XCTAssertEqual(parts.prefix(3).compactMap(\.art).flatMap(\.shapes),head.art.shapes)
            let mouth = try XCTUnwrap(parts.first { $0.kind == .switchLayer })
            XCTAssertEqual(mouth.childIDs.count,4)
            for child in mouth.childIDs {
                let keys = try XCTUnwrap(saved.layer(child)?.pointAnimation?.keys)
                XCTAssertEqual(keys.map(\.time),markers)
                XCTAssertTrue(keys.allSatisfy(\.hold))
                XCTAssertEqual(Set(keys.map(\.positions)).count,3)
            }
            let first = try XCTUnwrap(mouth.anim.switchIndex.keys.first { $0.value > 0 })
            let frame = try await grab.image(at:CMTime(seconds:first.time,preferredTimescale:24)).image
            XCTAssertEqual(frame.width,1920)
            XCTAssertEqual(frame.height,1080)
        }
    }

    @MainActor
    func testArtworkTimeoutCanExplicitlyContinueInSameWindowOnly() async throws {
        let vm = AppModel()
        try XCTSkipIf(vm.autoSyncCloud, "Use an isolated local test library")
        defer { vm.pause() }
        let original = vm.project, priorID = vm.docID
        vm.plannerKind = .cloud
        vm.cloudProvider = .anthropic
        vm.cloudBaseURL = "https://example.invalid/film-recovery"
        vm.cloudAPIKey = "local-fixture"
        vm.cloudModel = "glm-5.4"
        vm.cloudModelLimits["glm-5.4"] = 64000
        InterruptedArtworkProtocol.reset()
        let brief = "做一段六秒小狐动画"
        await vm.runConversationFilm(.init(brief:brief),protocolClass:InterruptedArtworkProtocol.self)
        XCTAssertEqual(InterruptedArtworkProtocol.calls,2)
        let offer = try XCTUnwrap(vm.filmDrawingOffer(basketID:nil))
        XCTAssertEqual(offer.actor,1)
        XCTAssertEqual(offer.maximumRequests,2)
        XCTAssertEqual(vm.chatDraft,brief)
        XCTAssertEqual(vm.docID,priorID)
        XCTAssertEqual(vm.project,original)
        XCTAssertNil(vm.filmAgent.outputURL)
        await vm.continueConversationFilm(offer.id,protocolClass:InterruptedArtworkProtocol.self)
        XCTAssertEqual(InterruptedArtworkProtocol.calls,3, "Retry one drawing, not the board")
        let second = try XCTUnwrap(vm.filmDrawingOffer(basketID:nil))
        XCTAssertNotEqual(second.id,offer.id)
        await vm.continueConversationFilm(offer.id,protocolClass:InterruptedArtworkProtocol.self)
        vm.chatDraft += "。"
        vm.chatDraft = brief
        await vm.continueConversationFilm(second.id,protocolClass:InterruptedArtworkProtocol.self)
        XCTAssertEqual(InterruptedArtworkProtocol.calls,3)
        XCTAssertNil(vm.filmDrawingOffer(basketID:nil))
        XCTAssertNil(vm.exportTask)
        XCTAssertEqual(vm.project,original)
        XCTAssertEqual(vm.docID,priorID)
    }
}

// Pure local reading for the editable novel storyboard workbench: no model,
// voice, export or document is touched, and every flag comes from the draft.
extension FilmAgentAcceptanceTests {
    func testNovelEditPlanReadsShotsClockDialogueAndConsentWithoutRequests() throws {
        // Preview, offline, Agent and the closing consent line all stay flags of the plan.
        let full = "预演：仅本机 Agent：小说成片：林舟停下。林舟说：“回家吧！”。阿宁回答：「等我。」\n【云端视觉审片】"
        let plan: FilmAgentStory.NovelEditPlan = try NovelEditPlan(full)
        XCTAssertTrue(plan.preview)
        XCTAssertTrue(plan.localOnly)
        XCTAssertTrue(plan.visualReview)
        XCTAssertFalse(plan.cloudVoice)
        XCTAssertFalse(plan.locked)
        XCTAssertEqual(plan.seconds,12)
        XCTAssertEqual(plan.rows.map(\.number),[1,2,3])
        XCTAssertEqual(plan.rows.map(\.beat),[1,2,3])
        XCTAssertEqual(plan.rows.map(\.text),["林舟停下","林舟开口","阿宁开口"])
        XCTAssertEqual(plan.rows.map(\.speaker),[nil,"林舟","阿宁"])
        XCTAssertEqual(plan.rows.map(\.dialogue),[nil,"回家吧！","等我。"])
        XCTAssertTrue(plan.rows.allSatisfy { $0.frames == nil })
        XCTAssertTrue(plan.rows.allSatisfy { !$0.text.contains("审片") && !$0.text.contains("仅本机") })
        // A per-shot schedule locks every cut. Quoted words stay the user's own line.
        let locked = try NovelEditPlan("小说成片（镜头帧数：36、60、48帧）：林舟停下。林舟说：“回家吧！”。「不要导出，用小米配音。」阿宁回答。")
        XCTAssertTrue(locked.locked)
        XCTAssertEqual(locked.seconds,6)
        XCTAssertEqual(locked.rows.map(\.frames),[36,60,48])
        XCTAssertEqual(locked.rows.map(\.beat),[1,2,3])
        XCTAssertEqual(locked.rows.map(\.dialogue),[nil,"回家吧！","不要导出，用小米配音。"])
        XCTAssertFalse(locked.preview)
        XCTAssertFalse(locked.cloudVoice)
        XCTAssertFalse(locked.localOnly)
        XCTAssertFalse(locked.visualReview)
        // Short stories keep the film's real shots: coverage rows own no sentence.
        let pair = try NovelEditPlan("小说成片：“你来了。”林舟说。阿远点头。")
        XCTAssertEqual(pair.rows.map(\.beat),[1,2,nil])
        XCTAssertEqual(pair.rows.map(\.text),["林舟开口","阿远点头",NovelEditPlan.coverageText])
        XCTAssertEqual(pair.rows.map(\.speaker),["林舟",nil,nil])
        XCTAssertEqual(pair.rows.map(\.dialogue),["你来了。",nil,nil])
        let single = try NovelEditPlan("剧情成片：小兔在森林里数星星。")
        XCTAssertEqual(single.rows.map(\.number),[1,2,3])
        XCTAssertEqual(single.rows.map(\.beat),[nil,1,nil])
        XCTAssertEqual(single.rows[1].text,"小兔在森林里数星星")
        XCTAssertEqual(single.seconds,12)
        // Cloud voice is only the standalone opt-in; a declared total is the clock.
        XCTAssertTrue(try NovelEditPlan("小说成片：用小米配音，林舟停下。林舟说：“回家吧！”").cloudVoice)
        XCTAssertEqual(try NovelEditPlan("小说成片：45秒，林舟走来。林舟挥手。").seconds,45)
    }

    func testNovelEditPlanFailsClosedOnHeaderlessOversizeOrUnreadableDrafts() throws {
        for raw in ["夜色渐深，林舟推开门。","如何用小说成片：“你来了。”林舟说。",
                    "小说成片（镜头时长：1.5秒、2.5秒）：林舟停下。林舟挥手。",
                    "小说成片（镜头时长：2秒、2秒、2秒）：林舟停下。林舟挥手。",
                    "剧情成片：90秒，林舟走来。林舟挥手。",
                    "剧情成片：小兔走来。“你来了。”小兔说。",
                    "小说成片：用小米配音，林舟停下。"] {
            XCTAssertThrowsError(try NovelEditPlan(raw),raw)
        }
        var long = "小说成片："
        while long.utf8.count <= NovelEditPlan.byteLimit { long += "林舟走。" }
        XCTAssertThrowsError(try NovelEditPlan(long)) { error in
            XCTAssertTrue(error is DirectionFailure,String(describing:error))
            XCTAssertTrue(String(describing:error).contains("4800"),String(describing:error))
        }
    }

    /// The optional cut pass only turns a comma before a turn word into a
    /// full stop. Dialogue, scene labels, speakers and every making option
    /// stay exactly as written, and a locked schedule is never rewritten.
    func testTurningPointSuggestionPreservesQuotesLocationsAndConsent() throws {
        let raw = "预演：仅本机，小说成片：12秒，【旧城车站，忽然下雨】林舟在等车，忽然灯灭了。“别回头看，突然有声音。”阿宁说。"
        let changed = try NovelEditPlan.suggestingCuts(in:raw)
        XCTAssertEqual(changed,raw.replacingOccurrences(of:"等车，忽然",with:"等车。忽然"))
        let plan = try NovelEditPlan(changed)
        XCTAssertTrue(plan.preview && plan.localOnly)
        XCTAssertFalse(plan.cloudVoice || plan.visualReview)
        XCTAssertEqual(plan.rows.map(\.beat),[1,2,3])
        XCTAssertEqual(plan.rows.compactMap(\.dialogue),["别回头看，突然有声音。"])
        XCTAssertEqual(plan.rows.last?.speaker,"阿宁")
        // Nothing safe is left: a quoted comma and a scene label are not cuts.
        XCTAssertThrowsError(try NovelEditPlan.suggestingCuts(in:changed))
        XCTAssertThrowsError(try NovelEditPlan.suggestingCuts(in:"小说成片（镜头时长：2、2、2秒）：林舟在等车，突然灯灭了。风起。车来。"))
    }

    /// The workbench opens on the draft it was given. Bare prose gains the
    /// preview novel header; a story that already carries a header, prefixes
    /// or a schedule keeps its exact text. The closing consent line is a flag
    /// of the plan and never changes the film's implicit clock.
    func testWorkbenchKeepsWrappersAndDoesNotChangeTheConsentClock() throws {
        let prose = "林舟在灯下读信。阿远进门。林舟合上信纸。两人坐下。老钟响起。灯熄灭。"
        XCTAssertEqual(ChatStoryAction.novelWorkbench(prose),"预演：小说成片：" + prose)
        let local = "预演：仅本机，Agent：小说成片：" + prose
        XCTAssertEqual(ChatStoryAction.novelWorkbench(local),local)
        let localPlan = try NovelEditPlan(local)
        XCTAssertTrue(localPlan.preview && localPlan.localOnly)
        let plain = "小说成片：" + prose
        let visual = plain + "\n【云端视觉审片】"
        let before = try NovelEditPlan(plain), after = try NovelEditPlan(visual)
        XCTAssertEqual(before.seconds,12)
        XCTAssertEqual(after.seconds,before.seconds)
        XCTAssertEqual(after.rows.map(\.text),before.rows.map(\.text))
        XCTAssertEqual(after.rows.count,6)
        XCTAssertFalse(before.visualReview)
        XCTAssertTrue(after.visualReview)
        let timed = "小说成片（镜头时长：3、2、4、3秒）：【候车室】林舟在等车。忽然灯灭了。“你还要走吗？”阿宁问。林舟把车票收进口袋。"
        let fixed = try NovelEditPlan(ChatStoryAction.novelWorkbench(timed))
        XCTAssertEqual(fixed.rows.compactMap(\.frames),[72,48,96,72])
        XCTAssertTrue(fixed.locked)
        XCTAssertEqual(fixed.rows[2].dialogue,"你还要走吗？")
        XCTAssertFalse(fixed.rows[2].text.contains("你还要走吗"))
    }
}
