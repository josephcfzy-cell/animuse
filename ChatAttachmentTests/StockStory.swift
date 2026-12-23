import Foundation

/// Test-side stand-in for the offline story generator the app removed
/// (876f645 left a stub that throws, 5c10e5e deleted it). It rebuilds the
/// storyboard that generator read from a story without any stock artwork:
/// attached actors, the neutral host drawing for an actor without an
/// attachment, and a camera-only film for a story without actors. The
/// attachment composer, stage compiler, project pack and HTML export under
/// test are the production ones.
enum StockStory {
    /// The storyboard of a story. `actorIDs` are the attachments staged as
    /// actors, in order. A story body gets one shot per sentence; a plain
    /// request gets the four beats the generator used to infer.
    static func script(_ brief:String, actorIDs:[UUID], hasBackdrop:Bool) throws -> FilmAgentStory.Script {
        let body = FilmAgentStory.storyBody(brief)
        let sentences = body.map { FilmAgentStory.storyBeats($0) } ?? []
        if body != nil {
            guard !sentences.isEmpty, sentences.count <= 24 else {
                throw DirectionFailure("本机分镜支持 1–24 句剧情。长故事请分场制作。")
            }
        }
        let known = actorIDs.isEmpty && brief.contains("空镜") ? [] : FilmAgentStory.cast(brief)
        let n = max(known.count, actorIDs.count)
        guard n <= 3 else { throw DirectionFailure("这一版最多三位演员，请减少角色后重试。") }
        let names = (0..<n).map { known.indices.contains($0) ? known[$0] : "角色 \($0+1)" }
        let roles = names.enumerated().map { i, name in
            DirectorBoard.Role(name:name, design:actorIDs.indices.contains(i) ? "本机素材" : "中性测试角色")
        }
        let sources:[DirectorStage.Source] = names.indices.map { i in
            actorIDs.indices.contains(i) ? .branch(actorIDs[i]) : .drawing(DirectorFixture.drawing)
        }
        func walking(_ text:String) -> Bool {
            ["走","跑","奔","前行","散步","迈步","walk","run"].contains(where:text.contains)
        }
        // Stage positions in percent; a lone actor asked to walk left travels
        // to the left of the stage.
        func places(_ text:String) -> (near:[Int], end:[Int]) {
            let reverse = n == 1 && FilmAgentStory.walkingDirection(text.lowercased()) == -1
            switch n {
            case 1: return (reverse ? [26] : [44], reverse ? [14] : [63])
            case 2: return ([30,74],[37,65])
            case 3: return ([21,50,79],[25,50,75])
            default: return ([],[])
            }
        }
        let shots:[DirectorBoard.Shot]
        if body != nil {
            shots = sentences.enumerated().map { i,sentence in
                let places = places(sentence)
                return .init(beat:String(sentence.prefix(90)), lens:n == 0 ? (i == 0 ? "全景" : "推进") : "全景",
                             moves:Array(repeating:walking(sentence) ? "前行" : "静候",count:n),
                             end:walking(sentence) ? places.end : places.near, weight:3)
            }
        } else {
            let move = walking(brief) ? "前行" : "静候"
            let places = places(brief)
            shots = [
                .init(beat:"循光入画", lens:"全景", moves:Array(repeating:move,count:n), end:places.near, weight:4),
                .init(beat:"停步，发现微光", lens:"全景", moves:Array(repeating:"回望",count:n), end:places.near, weight:2),
                .init(beat:"再向前几步", lens:"推进", moves:Array(repeating:move,count:n), end:places.end, weight:4),
                .init(beat:"回身，目送", lens:"拉远", moves:Array(repeating:"回望",count:n), end:places.end, weight:3)
            ]
        }
        let title = names.first ?? "空镜"
        let board = DirectorBoard(title:title, setting:"测试场地", cast:roles, shots:shots)
        if n > 0 { _ = try board.checked(brief:brief) }
        return FilmAgentStory.Script(board:board, sources:sources)
    }

    /// A camera-only film: the clock, a marker per shot and a slow push over
    /// fixed camera points. The scenery came from the removed stock sets; here
    /// the attachments supply the backdrop.
    static func scenic(_ board:DirectorBoard, seconds:Int, hasBackdrop:Bool, brief:String = "") throws -> Project {
        guard hasBackdrop else { throw DirectionFailure("空镜成片需要背景素材。") }
        try board.validateClock(seconds)
        var p = Project(name:board.title)
        p.canvasWidth = 1920; p.canvasHeight = 1080; p.fps = 24
        p.duration = Double(seconds); p.camera.useTrackCenter = true
        p.backgroundHex = "#192536"; p.transparentBackground = false; p.loop = false; p.markers = []
        let points:[(Double,Double,Double)] = [
            (960,540,1),(925,524,1.10),(1004,511,1.22),(1032,546,1.16),(960,540,1)
        ]
        let cuts = board.cuts(seconds)
        for i in cuts.indices {
            let t = Double(cuts[i].lowerBound)/24
            p.markers?.append(Marker(time:t,name:"\(i+1) · \(board.shots[i].beat)",colorHex:"#FAB956"))
        }
        for i in 0...cuts.count {
            let point = points[i == cuts.count ? 4 : i % 4]
            let t = i == cuts.count ? p.duration : Double(cuts[i].lowerBound)/24
            p.camera.x.setKey(time:t,value:point.0)
            p.camera.y.setKey(time:t,value:point.1)
            p.camera.zoom.setKey(time:t,value:point.2)
        }
        try ProjectFile.validate(p)
        return p
    }
}
