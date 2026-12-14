import XCTest
@testable import Animuse

final class ProductionAgentTests:XCTestCase {
    func testBriefAndNoSubstitution() throws {
        XCTAssertTrue(DirectorRequest.routes("生成一段武松打虎的动画视频，影视级"))
        XCTAssertTrue(DirectorRequest.routes("帮我生成一段动画视频，14秒"))
        XCTAssertFalse(DirectorRequest.routes("导出当前工程的武松打虎视频"))
        XCTAssertFalse(DirectorRequest.routes("把武松打虎导出成 MP4"))
        XCTAssertTrue(DirectorRequest.conflict("cat",with:"不要猫"))
        XCTAssertTrue(DirectorRequest.conflict("cat",with:"location"))
        XCTAssertThrowsError(try DirectorBoard.legend.verifyCast(["李逵"]))
        XCTAssertNoThrow(try DirectorBoard.legend.verifyCast(["武松","猛虎"]))
        XCTAssertFalse(DirectorRequest.routes("制作流程：移动武松打虎"))
        XCTAssertTrue(DirectorRequest.conflict("cat",with:"武松打虎"))
        XCTAssertEqual(DirectorRequest.length("做一段18秒动画"),18)
        var b = DirectorBoard.legend
        b.cast[1].name = "猫"
        XCTAssertThrowsError(try b.checked(brief:"武松打虎"))
        for unknown in ["tiger","location","猫头鹰","熊猫",""] {
            var p = Project()
            var spec = ActionSpec()
            spec.preset = "character"
            spec.shape = unknown
            var plan = PlanSpec()
            plan.actions = [spec]
            let report = ActionApplier.apply(plan,to:&p,at:0)
            XCTAssertEqual(report.items.first?.status,"unknown character")
            XCTAssertTrue(p.layers.isEmpty)
        }
    }

    func testLegendAndCuts() throws {
        let b = DirectorBoard.legend
        for seconds in 6...30 {
            let cuts = b.cuts(seconds)
            XCTAssertEqual(cuts.flatMap { Array($0) },Array(0..<(seconds*24)))
            XCTAssertTrue(cuts.allSatisfy { $0.count >= 12 })
        }
        let p = try DirectorStage.compile(b,brief:"武松打虎",seconds:12,
            sources:[.drawing(DirectorArt.hero),.drawing(DirectorArt.tiger)],original:Project())
        XCTAssertEqual(p.markersList.count,6)
        XCTAssertEqual(p.fps,24)
        XCTAssertEqual(p.layers.filter { $0.kind == .group }.count,2)
        XCTAssertFalse(p.layers.contains { $0.name.contains("猫") })
        XCTAssertGreaterThan(try XCTUnwrap(p.layers.first { $0.name == "猛虎 · 尾" }).anim.rotation.keys.count,60)
        XCTAssertGreaterThan(try XCTUnwrap(p.layers.first { $0.name == "武松 · 近臂" }).anim.rotation.keys.count,60)
        XCTAssertGreaterThan(p.camera.zoom.keys.count,60)
        let reread = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p))
        try ProjectFile.validate(reread)
        let tail = try XCTUnwrap(reread.layers.first { $0.name == "猛虎 · 尾" })
        for cut in b.cuts(12).dropLast() {
            let final = Double(cut.upperBound-1)/24
            let next = Double(cut.upperBound)/24
            for channel in [reread.camera.x,reread.camera.y,reread.camera.zoom,tail.anim.rotation] {
                let expected = channel.value(at:final)
                XCTAssertEqual(channel.value(at:final+0.75/24),expected,accuracy:1e-9)
                let incoming = try XCTUnwrap(channel.keys.first { $0.time == next })
                XCTAssertEqual(channel.value(at:next),incoming.value,accuracy:1e-9)
            }
        }
    }

    func testScoreFollowsExactFrames() throws {
        let b = DirectorBoard.legend
        for seconds in [6,12,30] {
            let mix = try b.music(seconds)
            XCTAssertEqual(mix.clips.count,1+b.shots.count)
            for (i,range) in b.cuts(seconds).enumerated() {
                let cue = mix.clips[i+1]
                XCTAssertEqual(cue.score?.frames,range.count*2000)
                XCTAssertEqual(cue.start,Double(range.lowerBound)/24,accuracy:0.00001)
            }
        }
    }

    func testLogPersistenceAndReset() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:path) }
        let log = DiagLog(fileURL:path)
        for i in 0..<500 { log.add("制作","镜号 \(i)") }
        log.flush()
        XCTAssertFalse(log.writeFailed)
        let copy = DiagLog(fileURL:path)
        copy.loadFromDisk()
        XCTAssertEqual(copy.lines.count,400)
        XCTAssertEqual(copy.lines.first?.message,"镜号 100")
        log.clear()
        log.add("制作","第一行\n第二行")
        log.flush()
        let latest = DiagLog(fileURL:path)
        latest.loadFromDisk()
        XCTAssertEqual(latest.lines.map(\.message),["第一行 第二行"])
    }

    func testBadBoardAndDiagnostics() {
        var b = DirectorBoard.legend
        b.shots[2].end = [32,33]
        XCTAssertThrowsError(try b.checked(brief:"武松打虎"))
        b = .legend
        b.shots[0].moves.removeLast()
        XCTAssertThrowsError(try b.checked(brief:"武松打虎"))
        for value in ["密钥：private1234","Authorization: Bearer private1234","\"apiKey\":\"private1234\""] {
            XCTAssertFalse(DiagLog.redacted(value).contains("private1234"))
        }
    }
}
