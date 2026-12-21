import XCTest
import ImageIO
@preconcurrency import AVFoundation
@testable import Animuse

/// Only signed Apple runs count as native evidence. The desktop tests exercise
/// the same editor controller and archive, not Metal or AVFoundation.
final class MixedDeliveryAcceptanceTests: XCTestCase {
    @MainActor
    func testApprovedBatchRangeAndPortablePackage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let tone = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try AcceptanceFixture.writeCues(tone)
        defer { try? FileManager.default.removeItem(at:tone) }
        var p = AcceptanceFixture.scene()
        p.audio = AudioTrack(fileName:tone.lastPathComponent,displayName:"Pulse",duration:4)
        try p.setFrameRate(numerator:30000,denominator:1001)
        try p.masterInsert(source:0,start:21,count:3,at:0,scene:"Original")
        let vm = AppModel()
        vm.project = try ProjectFile.decode(JSONEncoder().encode(p))
        let action = try XCTUnwrap(StudioRenderPlan.localPlan("生成批渲染清单 2到37帧 有声")?.actions.first)
        _ = vm.presentStudioHandoff(action,inChat:false)
        guard let request = vm.pendingStudioHandoff, case .renderPlan(let plan) = request.kind else {
            return XCTFail("Missing review")
        }
        XCTAssertEqual(plan.range,2..<38)
        XCTAssertNil(vm.exportTask)
        let attempt = try vm.startMixedDelivery(plan)
        let work = try XCTUnwrap(vm.exportTask)
        XCTAssertTrue(vm.exportEpoch == attempt)
        XCTAssertThrowsError(try vm.startMixedDelivery(plan))
        await work.value
        XCTAssertEqual(vm.project,p)
        XCTAssertNil(vm.exportTask)
        let zip = try XCTUnwrap(vm.exportResult)
        defer { try? FileManager.default.removeItem(at:zip) }
        let entries = try ZipReader.read(Data(contentsOf:zip))
        XCTAssertEqual(entries.map(\.name),["Cut.mp4","First.jpg","Last.tiff","Jobs.json"])
        guard entries.count == 4 else { return XCTFail("Incomplete archive") }
        XCTAssertEqual(String(decoding:entries[3].data,as:UTF8.self),try plan.manifest())
        for i in [1,2] {
            let source = try XCTUnwrap(CGImageSourceCreateWithData(entries[i].data as CFData,nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
            XCTAssertEqual(image.width,i == 1 ? 160 : 320)
            XCTAssertEqual(image.height,i == 1 ? 90 : 180)
        }
        let movie = root.appendingPathComponent("Cut.mp4")
        try entries[0].data.write(to:movie)
        let spec = BatchMovieSpec(width:320,height:180,fps:30,frames:36,hasAudio:true,frameRateDenominator:1001)
        try await NativeBatchReel.verify(BatchMovie(url:movie,spec:spec))
        let tracks = try await AVURLAsset(url:movie).loadTracks(withMediaType:.audio)
        let sound = try XCTUnwrap(tracks.first)
        let range = try await sound.load(.timeRange)
        XCTAssertEqual(range.start.seconds,0,accuracy:1.0/48000)
        XCTAssertEqual(range.duration.seconds,spec.seconds(36),accuracy:1.0/48000)

        // The same confirmed native path must honor the source-frame chunks
        // and the requested transparent companions, not only emit Jobs.json.
        let text = "生成批渲染清单 2到37帧 静音 每13帧 附加tiff16"
        let segmented = try XCTUnwrap(StudioRenderPlan.localPlan(text)?.actions.first)
        _ = vm.presentStudioHandoff(segmented,inChat:false)
        guard let second = vm.pendingStudioHandoff, case .renderPlan(let approved) = second.kind else {
            return XCTFail("Missing segmented review")
        }
        var altered = approved
        altered.chunk = 14
        XCTAssertThrowsError(try vm.startMixedDelivery(altered))
        _ = try vm.startMixedDelivery(approved)
        let render = try XCTUnwrap(vm.exportTask)
        await render.value
        let archive = try XCTUnwrap(vm.exportResult)
        defer { try? FileManager.default.removeItem(at:archive) }
        let pieces = try ZipReader.read(Data(contentsOf:archive))
        XCTAssertEqual(pieces.count,42)
        for (i,first) in [2,15,28].enumerated() {
            let stem = String(format:"Cut-%03d",i+1)
            let file = try XCTUnwrap(pieces.first { $0.name == stem + ".mp4" })
            let path = root.appendingPathComponent(stem + ".mp4")
            try file.data.write(to:path)
            let count = min(13,38-first)
            let spec = BatchMovieSpec(width:320,height:180,fps:30,frames:count,hasAudio:false,frameRateDenominator:1001)
            try await NativeBatchReel.verify(BatchMovie(url:path,spec:spec))
            for frame in first..<(first+count) {
                let key = stem + String(format:"/frame_%05d.tiff",frame)
                let data = try XCTUnwrap(pieces.first { $0.name == key }?.data)
                let input = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData,nil))
                let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(input,0,nil))
                XCTAssertEqual(image.bitsPerComponent,16)
                XCTAssertEqual(image.width,320)
                XCTAssertEqual(image.height,180)
            }
        }
        XCTAssertEqual(vm.project,p)
    }

    func testPortraitSwitchMetalResidency() throws {
        var project = Project(name:"Minute hand")
        project.canvasWidth = 128; project.canvasHeight = 256; project.duration = 2
        try project.setFrameRate(numerator:60000,denominator:1001)
        var selector = Layer(name:"Switch",kind:.switchLayer)
        var children = [Layer]()
        for index in 0..<12 {
            let bounds = Rect(minX:12,minY:Double(8+index*17),maxX:104,maxY:Double(23+index*17))
            let art = VectorArt(shapes:[VectorShape(fillHex:"#E13739",commands:Shapes.rect(bounds))])
            children.append(Layer(name:"Stripe \(index)",kind:.vector,parentID:selector.id,order:index+1,art:art,bounds:art.bounds))
            selector.anim.switchIndex.setKey(time:project.frameClock.seconds(index*4),value:Double(index))
        }
        selector.childIDs = children.map(\.id)
        project.layers = [selector] + children
        let p = try ProjectFile.decode(JSONEncoder().encode(project))
        let full = try XCTUnwrap(Renderer.make()), streaming = try XCTUnwrap(Renderer.make())
        full.prepare(project:p)
        streaming.prepare(project:p,streamingShotAssets:true)
        for index in [0,3,4,5,27,24,16,44,19,1] {
            let t = p.frameClock.seconds(index)
            let reference = try XCTUnwrap(full.renderBGRA(project:p,time:t,width:128,height:256))
            let result = try XCTUnwrap(streaming.renderBGRA(project:p,time:t,width:128,height:256))
            XCTAssertEqual(result,reference)
            XCTAssertEqual(streaming.cache.cachedCount,1)
            XCTAssertEqual(full.cache.cachedCount,12)
            let probe = (64 + (15 + (index/4)*17)*128) * 4
            XCTAssertGreaterThan(result[probe+2],180)
            XCTAssertLessThan(result[probe+1],100)
        }
    }
}

extension MixedDeliveryAcceptanceTests {
    @MainActor
    func testPerItemReelRejectsBeforeEncodingThenMatchesGridAndMutes() async throws {
        let shelf = ProjectStore.library
        let original = UserDefaults.standard.string(forKey:"doc.last")
        let prefix = String(UUID().uuidString.prefix(8))
        let names = [prefix+"Large",prefix+"Small"]
        let handles = names.map { DocumentLibrary.draft(name:$0) }
        let sound = ProjectStore.audioDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer {
            for handle in handles { try? shelf.delete(id:handle.id,matching:handle) }
            try? FileManager.default.removeItem(at:sound)
            UserDefaults.standard.set(original,forKey:"doc.last")
        }
        try AcceptanceFixture.writeCues(sound)
        for i in handles.indices {
            var project = AcceptanceFixture.scene()
            if i == 0 { project.canvasWidth = 640; project.canvasHeight = 360 }
            project.audio = AudioTrack(fileName:sound.lastPathComponent,displayName:"Source",duration:4)
            try shelf.save(project,to:handles[i])
        }
        let vm = AppModel(openDocID:handles[0].id)
        vm.plannerKind = .builtin
        let queue = vm.renderQueue, initial = vm.project
        defer {
            queue.cancelAll()
            for job in queue.jobs {
                if case .completed(let movie) = job.state { try? FileManager.default.removeItem(at:movie.url) }
            }
            if !queue.isRunning { queue.clear() }
        }
        func run(_ prompt:String, shouldFail:Bool) async throws {
            await vm.sendChat(prompt)
            let proposal = try XCTUnwrap(vm.pendingStudioHandoff)
            guard case .studioRun(let approval) = proposal.kind else { return XCTFail("No local review") }
            XCTAssertEqual(approval.state,.ready)
            XCTAssertTrue(approval.review.entries.contains(where: { $0.contains("本段静音") }))
            XCTAssertFalse(queue.isRunning)
            await vm.approveStudioRun(proposal)
            for _ in 0..<1800 where queue.isRunning { try await Task.sleep(nanoseconds:50_000_000) }
            XCTAssertFalse(queue.isRunning)
            guard case .finished(_,let failed) = approval.state else { return XCTFail("No result") }
            XCTAssertEqual(failed,shouldFail)
            vm.finishStudioHandoff(proposal,confirm:false)
        }
        try await run("批量导出 \(names[0])、\(names[1]) 有声 合片 逐段：1原尺寸、2原尺寸静音",shouldFail:true)
        XCTAssertEqual(queue.jobs.count,3)
        for row in queue.jobs {
            guard case .failed(let reason) = row.state else { return XCTFail("Encoded before grid validation") }
            XCTAssertTrue(reason.hasPrefix("合片预检"))
        }
        let order = queue.jobs.map(\.id)
        try await run("重试未完成渲染 逐段：1半尺寸",shouldFail:false)
        XCTAssertEqual(order,queue.jobs.map(\.id))
        for (i,job) in queue.jobs.enumerated() {
            guard case .completed(let movie) = job.state else { return XCTFail("Missing MP4") }
            XCTAssertEqual(movie.spec,BatchMovieSpec(width:320,height:180,fps:24,frames:i == 2 ? 192 : 96,hasAudio:i != 1))
            try await NativeBatchReel.verify(movie)
        }
        XCTAssertEqual(vm.project,initial)
    }

    /// Requires Metal/AVFoundation. Isolated app test shelf; never switch or
    /// mutate the user's active document, or issue a provider request.
    @MainActor
    func testLocalChatBatchConsentNativeReelAndRetry() async throws {
        let shelf = ProjectStore.library
        let original = UserDefaults.standard.string(forKey:"doc.last")
        let unique = String(UUID().uuidString.prefix(10))
        let titles = [unique+"A",unique+"B"]
        let handles = titles.map { DocumentLibrary.draft(name:$0) }
        defer {
            for handle in handles { try? shelf.delete(id:handle.id,matching:handle) }
            UserDefaults.standard.set(original,forKey:"doc.last")
        }
        for (i,title) in titles.enumerated() {
            var scene = Project(name:title)
            scene.canvasWidth = 192; scene.canvasHeight = 128; scene.duration = 1; scene.fps = 24
            let ink = VectorShape(fillHex:i == 0 ? "#D8753C" : "#2797A8",commands:Shapes.circle(center:Vec2(48,64),r:18))
            let art = VectorArt(shapes:[ink])
            var layer = Layer(name:"云",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
            layer.anim.x.setKey(time:0,value:0); layer.anim.x.setKey(time:1,value:80)
            scene.layers = [layer]
            try shelf.save(scene,to:handles[i])
        }
        let vm = AppModel(openDocID:handles[0].id)
        XCTAssertEqual(vm.docID,handles[0].id)
        vm.plannerKind = .builtin
        let queue = vm.renderQueue, before = vm.project
        var retained = Set<URL>()
        defer {
            queue.cancelAll()
            for job in queue.jobs { if case .completed(let m) = job.state { retained.insert(m.url) } }
            for url in retained { try? FileManager.default.removeItem(at:url) }
            if !queue.isRunning { queue.clear() }
        }
        func confirm(_ text:String, cancelled:Bool = false) async throws {
            await vm.sendChat(text)
            let proposal = try XCTUnwrap(vm.pendingStudioHandoff)
            guard case .studioRun(let run) = proposal.kind else { return XCTFail("Expected a reviewed batch") }
            XCTAssertEqual(run.state,.ready)
            XCTAssertFalse(queue.isRunning)
            if cancelled {
                vm.finishStudioHandoff(proposal,confirm:false)
                await vm.approveStudioRun(proposal)
                XCTAssertTrue(queue.jobs.isEmpty)
                return
            }
            await vm.approveStudioRun(proposal)
            for _ in 0..<1800 where queue.isRunning { try await Task.sleep(nanoseconds:50_000_000) }
            XCTAssertFalse(queue.isRunning)
            guard case .finished(_,false) = run.state else { return XCTFail("Incomplete render: \(run.state)") }
            XCTAssertEqual(queue.jobs.count,3)
            for (i,row) in queue.jobs.enumerated() {
                guard case .completed(let movie) = row.state else { return XCTFail("no native movie") }
                retained.insert(movie.url)
                XCTAssertEqual(movie.spec.frames,i == 2 ? 48 : 24)
                XCTAssertEqual(movie.spec.width,96)
                XCTAssertFalse(movie.spec.hasAudio)
                try await NativeBatchReel.verify(movie)
            }
            vm.finishStudioHandoff(proposal,confirm:false)
        }
        let command = "批量导出 \(titles[0])、\(titles[1]) 静音 半尺寸 合片"
        try await confirm(command,cancelled:true)
        try await confirm(command)
        XCTAssertEqual(retained.count,3)
        try await confirm("重新渲染第2段")
        XCTAssertEqual(retained.count,5)
        XCTAssertEqual(vm.project,before)
        XCTAssertTrue(retained.allSatisfy { FileManager.default.fileExists(atPath:$0.path) })
    }
}
