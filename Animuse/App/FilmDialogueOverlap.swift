import Foundation

/// An authored J cut. Move the complete editable take, never the picture
/// cut or a slice of the waveform. Analysis uses the locally owned dry WAV.
enum FilmDialogueOverlap {
    struct Lead: Equatable {
        let take: Int
        let shot: Int
        let listener: Int
        let audioStart: Int
        let pictureStart: Int
        var offscreen: Range<Int> { audioStart..<pictureStart }
    }
    struct Coverage {
        var offscreen: [UUID:[Range<Int>]] = [:]
        var cameraLocks = Set<Int>()
        func excusesCamera(_ mouth:UUID,frame:Int) -> Bool {
            offscreen[mouth]?.contains(where:{ $0.contains(frame) }) == true
        }
    }

    private static func firstClause(_ text:String) -> Substring {
        let clean = text.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:#"^\d{1,2}\s*秒\s*[，,]\s*"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"^【[^】]+】\s*"#,with:"",options:.regularExpression)
        return clean.prefix { $0 != "，" && $0 != "," }
    }

    static func hasRequest(_ story:String) -> Bool {
        FilmAgentStory.storyBody(story).map {
            FilmAgentStory.storyBeats($0).contains { firstClause($0).hasPrefix("对白提前") }
        } ?? false
    }

    static func leads(_ plan:FilmAgentStory.VoicePlan,board:DirectorBoard,seconds:Int) throws -> [Int:Lead] {
        guard hasRequest(plan.story), let body = FilmAgentStory.storyBody(plan.story) else { return [:] }
        guard !plan.story.contains("对白不跨镜"), !plan.story.contains("台词不跨镜") else {
            throw DirectionFailure("对白提前会跨镜，不能和「对白不跨镜」同时使用。")
        }
        let beats = FilmAgentStory.storyBeats(body), cuts = board.cuts(seconds)
        let places = try FilmAgentStory.locations(plan.story,board:board)
        let shift = plan.beatCount == 1 ? 1 : 0
        let authored = Set(plan.speakingBeats.map { $0+shift })
        var result = [Int:Lead]()
        for (i,beat) in beats.enumerated() {
            let part = firstClause(beat)
            guard part.hasPrefix("对白提前") else { continue }
            let shot = i+shift
            let digits = part.dropFirst(4).dropLast()
            guard part.last == "帧", (1...2).contains(digits.count),
                  digits.utf8.allSatisfy({ (48...57).contains($0) }),
                  let pre = Int(digits), (4...18).contains(pre),
                  let take = plan.speakingBeats.firstIndex(of:i), i > 0, cuts.indices.contains(shot) else {
                throw DirectionFailure("请在说话镜头开头写「对白提前8帧，角色说：…」，允许 4–18 帧，并先安排听者镜头。")
            }
            let previous = shot-1
            let reaction = beats[i-1]
            guard places[previous] == places[shot], !authored.contains(previous),
                  pre <= cuts[previous].count-4, reaction.contains("反应特写"),
                  let listener = DirectorBoard.focusIndex(board.shots[previous].lens,count:board.cast.count) else {
                throw DirectionFailure("镜 \(shot+1) 的提前对白需要同场上一镜的听者反应特写，且前镜保留至少 4 帧不被占用。")
            }
            let role = board.cast[listener].name
            let named = board.cast.indices.filter { reaction.contains(board.cast[$0].name) ||
                FilmAgentStory.cast(reaction).contains(board.cast[$0].name) }
            guard named == [listener] else {
                throw DirectionFailure("请写明上一镜的听者，例如「\(role)反应特写」，不要用未点名或多人同框反应。")
            }
            let boundary = cuts[shot].lowerBound
            result[take] = Lead(take:take,shot:shot,listener:listener,audioStart:boundary-pre,pictureStart:boundary)
        }
        return result
    }

    /// Geometry, not the model's lens label alone, must establish a real
    /// listener insert. Never flip a rig or widen an authored reaction.
    static func verify(_ leads:[Int:Lead],board:DirectorBoard,roles:[Int:Int],mouths:[Int:UUID],project p:Project) throws -> Coverage {
        guard !leads.isEmpty else { return .init() }
        guard p.camera.useTrackCenter, p.camera.multiplane == nil,
              p.camera.smartChannels == nil, p.camera.subjectCues == nil else {
            throw DirectionFailure("提前对白目前只验证平面机位，不改用其他相机。")
        }
        func head(_ role:Int) -> Layer? {
            let name = board.cast[role].name
            guard let root = p.layers.first(where:{ $0.name == name && $0.parentID == nil && $0.order == 30+role*50 })
            else { return nil }
            let branch = Set(p.descendants(ofLayer:root.id))
            let heads = p.layers.filter { branch.contains($0.id) && $0.name == name+" · 头" && $0.isRenderable }
            return heads.count == 1 ? heads.first : nil
        }
        func box(_ layer:Layer,_ pose:Pose) -> Rect? {
            guard pose.isVisible(layer), let m = pose.layerTransform[layer.id], !layer.bounds.isEmpty else { return nil }
            let b = layer.bounds, c = pose.camera.center, z = pose.camera.zoom
            let x = p.canvasWidth/2, y = p.canvasHeight/2
            let corners = [Vec2(b.minX,b.minY),Vec2(b.maxX,b.minY),Vec2(b.minX,b.maxY),Vec2(b.maxX,b.maxY)]
            return Rect.bounding(points:corners.map { (m.apply($0)-c)*z+Vec2(x,y) })
        }
        func inside(_ r:Rect) -> Bool {
            // The whole head must fit, including ears. Keep a small
            // digital guard band without imposing a large portrait margin.
            r.minX >= 8 && r.minY >= 8 && r.maxX <= p.canvasWidth-8 && r.maxY <= p.canvasHeight-8
        }
        var coverage = Coverage()
        for item in leads.values.sorted(by:{ $0.take < $1.take }) {
            guard let actor = roles[item.take], actor != item.listener, let speaker = head(actor),
                  let listener = head(item.listener), let mouth = mouths[actor], p.layer(mouth) != nil else {
                throw DirectionFailure("提前对白需要两位不同且有可识别头部的演员；旁白不使用这项功能。")
            }
            for frame in item.offscreen {
                try Task.checkCancellation()
                let pose = Pose(project:p,time:p.frameClock.seconds(frame))
                guard let visible = box(listener,pose), inside(visible), let hidden = box(speaker,pose),
                      hidden.maxX <= -4 || hidden.minX >= p.canvasWidth+4 ||
                      hidden.maxY <= -4 || hidden.minY >= p.canvasHeight+4 else {
                    throw DirectionFailure("镜 \(item.shot) 实际画面需看见听者，并把说话者完整留在画外。")
                }
            }
            let entry = Pose(project:p,time:p.frameClock.seconds(item.pictureStart))
            guard let revealed = box(speaker,entry), inside(revealed) else {
                throw DirectionFailure("镜 \(item.shot+1) 的入镜画面必须完整显示说话者的头部，未自动改动机位。")
            }
            coverage.offscreen[mouth,default:[]].append(item.offscreen)
            coverage.cameraLocks.formUnion([item.shot-1,item.shot])
        }
        return coverage
    }

    /// One frame of genuine sound either side of the edit. Don't use smoothed
    /// viseme levels, which can bleed across a silent frame in the dry take.
    static func audibleStart(_ lead:Lead,dry:URL) throws -> Int {
        guard let pcm = VoiceSamples.readWAV(dry,sampleRate:48_000),
              (2_000...1_440_000).contains(pcm.count) else {
            throw DirectionFailure("无法读取提前对白的干声。")
        }
        let divider = lead.offscreen.count
        var heard: [Int] = []
        for index in 0..<(pcm.count/2_000) {
            try Task.checkCancellation()
            let span = index*2_000..<(index+1)*2_000
            let square = pcm[span].reduce(0.0) { $0+Double($1)*Double($1) }
            if square >= 2_000*0.005*0.005 { heard.append(index) }
        }
        guard let first = heard.first, let last = heard.last, first < divider, last >= divider else {
            throw DirectionFailure("这句实际声音没有跨过画面切点。请调整提前帧数、台词长度或句首停顿，不会截断音轨。")
        }
        return lead.audioStart+first
    }
}
