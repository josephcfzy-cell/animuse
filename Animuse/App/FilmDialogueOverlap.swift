import Foundation

/// Authored J and L cuts. The complete editable dry take moves; the
/// picture cut never does. An L cut is back-timed only *after* synthesis.
enum FilmDialogueOverlap {
    struct Edit: Equatable {
        let take: Int
        let shot: Int
        let listener: Int
        let trailing: Bool
        let picture: Range<Int>
        let offscreen: Range<Int>
        var listenerShot: Int { trailing ? shot+1 : shot-1 }
        var cut: Int { trailing ? picture.upperBound : picture.lowerBound }
        var window: Range<Int> {
            trailing ? picture.lowerBound..<offscreen.upperBound : offscreen.lowerBound..<picture.upperBound
        }
    }
    struct Placement {
        let start: Int
        let heard: Int
        let frames: Int
    }
    struct Coverage {
        struct RearTurn {
            let mouth: UUID
            let visible: Range<Int>
            let away: Range<Int>
        }
        var rearTurns: [UUID:[RearTurn]] = [:]
        var offscreen: [UUID:[Range<Int>]] = [:]
        var cameraLocks = Set<Int>()
        // Protected editorial timing never excuses an off-screen speaking mouth.
        var timedLensLocks = Set<Int>()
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
            FilmAgentStory.storyBeats($0).contains {
                let part = firstClause($0)
                return part.hasPrefix("对白提前") || part.hasPrefix("对白延续")
            }
        } ?? false
    }

    static func edits(_ plan:FilmAgentStory.VoicePlan,board:DirectorBoard,seconds:Int) throws -> [Int:Edit] {
        guard hasRequest(plan.story), let body = FilmAgentStory.storyBody(plan.story) else { return [:] }
        guard !plan.story.contains("对白不跨镜"), !plan.story.contains("台词不跨镜") else {
            throw DirectionFailure("提前或延续对白会跨镜，不能和「对白不跨镜」同时使用。")
        }
        let beats = FilmAgentStory.storyBeats(body), cuts = board.cuts(seconds)
        guard cuts.count == max(3,plan.beatCount), beats.count == plan.beatCount else {
            throw DirectionFailure("镜头数量与对白不一致，请按句号分镜。")
        }
        let places = try FilmAgentStory.locations(plan.story,board:board)
        let authored = Set(plan.speakingBeats.map { FilmAgentStory.authoredShotIndex($0,count:plan.beatCount) })
        var result = [Int:Edit]()
        for (i,beat) in beats.enumerated() {
            let part = firstClause(beat)
            let trailing = part.hasPrefix("对白延续")
            guard trailing || part.hasPrefix("对白提前") else { continue }
            let directions = beat.components(separatedBy:CharacterSet(charactersIn:"，,")).filter {
                let clause = firstClause($0)
                return clause.hasPrefix("对白提前") || clause.hasPrefix("对白延续")
            }
            guard directions.count == 1 else {
                throw DirectionFailure("每句只允许一个跨镜方向，请将「对白提前」或「对白延续」放在说话镜头开头。")
            }
            let shot = FilmAgentStory.authoredShotIndex(i,count:plan.beatCount), other = trailing ? shot+1 : shot-1
            let reactionIndex = trailing ? i+1 : i-1
            let digits = part.dropFirst(4).dropLast()
            let direction = trailing ? "下一镜" : "上一镜"
            let command = trailing ? "对白延续" : "对白提前"
            guard part.last == "帧", (1...2).contains(digits.count),
                  digits.utf8.allSatisfy({ (48...57).contains($0) }),
                  let count = Int(digits), (4...18).contains(count),
                  let take = plan.speakingBeats.firstIndex(of:i),
                  beats.indices.contains(reactionIndex), cuts.indices.contains(other) else {
                throw DirectionFailure("请在说话镜头开头写「\(command)8帧，角色说：…」，允许 4–18 帧，并在\(direction)安排听者。")
            }
            let reaction = beats[reactionIndex]
            guard places[other] == places[shot], !authored.contains(other),
                  count <= cuts[other].count-4, reaction.contains("反应特写"),
                  let listener = DirectorBoard.focusIndex(board.shots[other].lens,count:board.cast.count) else {
                throw DirectionFailure("镜 \(shot+1) 的\(command)需要同场\(direction)的听者反应特写，且听者镜头保留至少 4 帧不被占用。")
            }
            let role = board.cast[listener].name
            let named = board.cast.indices.filter { reaction.contains(board.cast[$0].name) ||
                FilmAgentStory.cast(reaction).contains(board.cast[$0].name) }
            guard named == [listener] else {
                throw DirectionFailure("请写明\(direction)的听者，例如「\(role)反应特写」，不要用未点名或多人同框反应。")
            }
            let picture = cuts[shot]
            let offscreen = trailing ? picture.upperBound..<(picture.upperBound+count)
                                     : (picture.lowerBound-count)..<picture.lowerBound
            // When L and J share one insert, still reserve a breathing space;
            // never shorten an approved slot under the next speaker.
            guard !result.values.contains(where:{ $0.listenerShot == other &&
                    $0.offscreen.upperBound+4 > offscreen.lowerBound }), picture.count+count <= 720 else {
                throw DirectionFailure("跨镜对白需要给听者留下至少 4 帧空白，每句预留窗口不超过 30 秒。")
            }
            result[take] = Edit(take:take,shot:shot,listener:listener,trailing:trailing,
                                picture:picture,offscreen:offscreen)
        }
        return result
    }

    /// Facial acting is keyed to the speaking shot,
    /// not the first audio frame (a J cut can start inside a listener insert).
    static func pictureSlots(_ slots:[FilmAgentStory.VoicePlan.Slot],edits:[Int:Edit]) -> [FilmAgentStory.VoicePlan.Slot] {
        slots.enumerated().map { i,slot in
            guard let edit = edits[i] else { return slot }
            return .init(frames:edit.picture,actor:slot.actor,text:slot.text,acting:slot.acting)
        }
    }

    /// Geometry, not the model's lens label alone, must establish a real
    /// listener insert. Never flip a rig or widen an authored reaction.
    static func verify(_ edits:[Int:Edit],board:DirectorBoard,roles:[Int:Int],mouths:[Int:UUID],project p:Project) throws -> Coverage {
        guard !edits.isEmpty else { return .init() }
        guard p.camera.useTrackCenter, p.camera.multiplane == nil,
              p.camera.smartChannels == nil, p.camera.subjectCues == nil else {
            throw DirectionFailure("跨镜对白目前只验证平面机位，不改用其他相机。")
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
        for item in edits.values.sorted(by:{ $0.take < $1.take }) {
            guard let actor = roles[item.take], actor != item.listener, let speaker = head(actor),
                  let listener = head(item.listener), let mouth = mouths[actor], p.layer(mouth) != nil else {
                throw DirectionFailure("跨镜对白需要两位不同且有可识别头部的演员；旁白不使用这项功能。")
            }
            for frame in item.offscreen {
                try Task.checkCancellation()
                let pose = Pose(project:p,time:p.frameClock.seconds(frame))
                guard let visible = box(listener,pose), inside(visible), let hidden = box(speaker,pose),
                      hidden.maxX <= -4 || hidden.minX >= p.canvasWidth+4 ||
                      hidden.maxY <= -4 || hidden.minY >= p.canvasHeight+4 else {
                    throw DirectionFailure("镜 \(item.listenerShot+1) 实际画面需看见听者，并把说话者完整留在画外。")
                }
            }
            let entry = Pose(project:p,time:p.frameClock.seconds(item.trailing ? item.cut-1 : item.cut))
            guard let revealed = box(speaker,entry), inside(revealed) else {
                throw DirectionFailure("镜 \(item.shot+1) 的切点画面必须完整显示说话者的头部，未自动改动机位。")
            }
            coverage.offscreen[mouth,default:[]].append(item.offscreen)
            coverage.cameraLocks.formUnion([item.listenerShot,item.shot])
        }
        return coverage
    }

    /// Derive the final placement from the compact, frame-aligned PCM16
    /// stem. Never use the length of the padded synthesis slot or smoothed
    /// visemes to prove that dialogue audibly crosses the cut.
    static func place(_ edit:Edit,dry:URL) throws -> Placement {
        guard let pcm = VoiceSamples.readWAV(dry,sampleRate:48_000),
              pcm.count.isMultiple(of:2_000), (2_000...1_440_000).contains(pcm.count) else {
            throw DirectionFailure("无法读取跨镜对白的干声。")
        }
        let frames = pcm.count/2_000
        let start = edit.trailing ? edit.window.upperBound-frames : edit.window.lowerBound
        let divider = edit.cut-start
        guard frames <= edit.window.count, divider > 0, divider < frames else {
            throw DirectionFailure("实际干声无法完整跨过画面切点，请检查台词长度和跨镜帧数。")
        }
        var heard = [Int]()
        for index in 0..<frames {
            try Task.checkCancellation()
            let span = index*2_000..<(index+1)*2_000
            let square = pcm[span].reduce(0.0) { $0+Double($1)*Double($1) }
            if square >= 2_000*0.005*0.005 { heard.append(index) }
        }
        guard let first = heard.first, let last = heard.last, first < divider, last >= divider,
              !edit.trailing || (heard.contains(divider-1) && heard.contains(divider) && last == frames-1) else {
            throw DirectionFailure("实际干声在切点或延续末尾没有声音。请调整跨镜帧数、台词长度或停顿，不会截断音轨。")
        }
        return Placement(start:start,heard:start+first,frames:frames)
    }
}
