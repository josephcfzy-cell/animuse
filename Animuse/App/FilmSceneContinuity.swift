import Foundation

/// Match an explicitly revisited set to the blocking left on its previous
/// visit. Never infer time travel from a background name or a model beat.
enum FilmSceneContinuity {
    struct Staging {
        let start: [Int]
        let end: [Int]
        let recalled: Int?
        let matchCamera: Bool
        let limited: Bool
    }
    private struct Exit {
        let index: Int
        let position: [Int]
        let heading: [Int?]
    }

    static func initial(_ count:Int) -> [Int] {
        count == 1 ? [34] : count == 2 ? [19,84] : [16,50,84]
    }

    /// On a new model-directed board, a fully stationary opening mark
    /// is the actual start, including when the actor moves an arm. Do not
    /// measure that gesture from the walk-in default and drop its curves.
    /// A matched walk, a return to an earlier scene, or any contact keeps
    /// the existing continuity rules for the entire formation.
    static func opening(_ board:DirectorBoard,brief:String) -> [Int] {
        let standard=initial(board.cast.count)
        guard let first=board.shots.first,(1...3).contains(board.cast.count),
              first.end.count==board.cast.count,first.moves.count==board.cast.count else { return standard }
        let lines=FilmAgentStory.storyBody(brief).map(FilmAgentStory.storyBeats) ?? []
        if let marks=FilmWalkMatch.openingMarks(lines,cast:board.cast) { return marks }
        guard board.originalLook?.style != nil,allowed(first.end),recalledShots(brief).isEmpty,
              first.actorView==nil,first.duel==nil,first.handoff==nil,first.carry==nil,first.prop==nil,
              first.moves.allSatisfy({ ["静候","表情","点头","摇头","挥手","鞠躬","回望"].contains($0) }),
              first.originalPerformance?.contains(where:{ $0.travel != nil }) != true else { return standard }
        return first.end
    }

    /// User wording has to start the shot, not be buried in a quoted line,
    /// a model's restatement, or a character name like "切回".
    private static func recall(_ beat:String) -> Bool {
        let b = beat.trimmingCharacters(in:.whitespacesAndNewlines)
        if b.hasPrefix("切回【") { return true }
        if b.hasPrefix("【"), let close = b.firstIndex(of:"】") {
            let after = b[b.index(after:close)...].trimmingCharacters(in:.whitespacesAndNewlines)
            return after == "接回原场" || after.hasPrefix("接回原场，") || after.hasPrefix("接回原场,")
        }
        return false
    }

    static func requested(_ brief:String) -> Bool {
        FilmAgentStory.storyBody(brief).map { FilmAgentStory.storyBeats($0).contains(where:recall) } ?? false
    }

    /// Restoring a previous exit constrains the incoming shot. Earlier
    /// stationary curves finish at zero and may keep their full performance.
    static func recalledShots(_ brief:String) -> Set<Int> {
        guard let body = FilmAgentStory.storyBody(brief) else { return [] }
        let beats = FilmAgentStory.shotBeatAlignment(FilmAgentStory.storyBeats(body))
        return Set(beats.indices.filter { recall(beats[$0] ?? "") })
    }

    /// A camera edit must protect both ends of the remembered camera cut.
    static func cameraLocks(_ staging:[Staging]) -> Set<Int> {
        var result = Set<Int>()
        for (i,shot) in staging.enumerated() {
            guard let source = shot.recalled else { continue }
            result.insert(i)
            if shot.matchCamera { result.insert(source) }
        }
        return result
    }

    static func plan(_ board:DirectorBoard,brief:String,places:[String]) throws -> [Staging] {
        guard places.count == board.shots.count, (1...3).contains(board.cast.count) else {
            throw DirectionFailure("镜头与场地无法对应。")
        }
        var old = opening(board,brief:brief), current = old
        var heading = [Int?](repeating:nil,count:board.cast.count)
        var exits: [String:Exit] = [:]
        var changed = false
        let authored = FilmAgentStory.storyBody(brief).map(FilmAgentStory.storyBeats) ?? []
        let beats = FilmAgentStory.shotBeatAlignment(authored)
        if let first = authored.first,recall(first) {
            // Synthetic establishing coverage is not a prior visit.
            throw DirectionFailure("首句要求切回未建立的场景。请先拍摄该场景，再切到别处。")
        }
        let staged = try board.shots.enumerated().map { i,shot in
            try Task.checkCancellation()
            let place = places[i]
            // A one-/two-sentence script can add synthetic opening/closing
            // coverage, but that cannot hide an invalid recall on a real beat.
            let beat = beats.indices.contains(i) ? (beats[i] ?? "") : ""
            var last: Exit?
            if recall(beat) {
                guard i > 0, let saved = exits[place] else {
                    throw DirectionFailure("第 \(i+1) 镜要求切回未建立的场景。请先拍摄该场景，切到别处后再切回。")
                }
                guard place != places[i-1] else {
                    throw DirectionFailure("第 \(i+1) 镜已在这个场景。请直接写动作或想切换的机位。")
                }
                last = saved
                current = saved.position
                heading = saved.heading
                changed = true
            }
            let start = current
            let move = current.indices.filter { DirectorBoard.isWalk(shot.moves[$0]) || shot.moves[$0] == "扑跃" || shot.airborneCatch }
            var delta = zip(old,shot.end).map { $1-$0 }
            if last != nil {
                let clauses = beat.components(separatedBy:CharacterSet(charactersIn:"，,、"))
                let motionClauses = clauses.filter { $0.contains("走") || $0.contains("跑") ||
                    $0.contains("前行") || $0.contains("迈步") || $0.contains("散步") || $0.contains("跃") }
                let signed = motionClauses.compactMap(FilmAgentStory.walkingDirection)
                // A simple single direction applies to one moving actor or
                // an expressly coordinated movement. Complex or contradictory
                // directions stay with the already validated shot.
                if signed.count == 1, move.count == 1 || motionClauses.contains(where:{ $0.contains("一起") || $0.contains("两人") }) {
                    for actor in move { delta[actor] = abs(delta[actor])*signed[0] }
                } else if signed.isEmpty, !motionClauses.contains(where:{ clause in
                    ["转身","回头","掉头","折返","往回","向左","向右","往左","往右","朝左","朝右","从左","从右","left","right"]
                        .contains(where:clause.contains)
                }) {
                    for actor in move {
                        if let prior = heading[actor] { delta[actor] = abs(delta[actor])*prior }
                    }
                }
            }
            // Keep every actor in the original ordered stage. Uniformly
            // shorten displacement if the restored formation has less room.
            // Truncation toward zero plus a final exact check avoids a
            // rounded overlap at the minimum spacing.
            var limit = false
            if changed {
                let desired = zip(start,delta).map { $0+$1 }
                if Self.allowed(desired) { current = desired }
                else {
                    limit = true
                    for scale in stride(from:255,through:0,by:-1) {
                        let candidate = start.indices.map { start[$0]+delta[$0]*scale/256 }
                        if Self.allowed(candidate) { current = candidate; break }
                    }
                }
            } else { current = shot.end }
            for actor in move where current[actor] != start[actor] {
                heading[actor] = current[actor] > start[actor] ? 1 : -1
            }
            let explicitLens = ["固定机位","特写","全景","双人","横移","换机位","推近","推进","拉远","摇镜","俯拍","仰拍"].contains(where:beat.contains)
            let subject = DirectorBoard.focusIndex(shot,count:board.cast.count)
            let priorSubject = last.flatMap { DirectorBoard.focusIndex(board.shots[$0.index],count:board.cast.count) }
            // Never replace an explicitly requested angle or start a group
            // shot on a prior close-up that leaves actors out of frame.
            let match = last != nil && !explicitLens && (priorSubject == nil || priorSubject == subject)
            exits[place] = Exit(index:i,position:current,heading:heading)
            old = shot.end
            return Staging(start:start,end:current,recalled:last?.index,matchCamera:match,limited:limit)
        }
        // An explicit return owns its saved positions, including the
        // approach to the shot that established them.
        guard board.originalLook?.style != nil,!changed else { return staged }
        return planted(staged,board:board,places:places)
    }

    /// The first mark of a hold describes the composition. Only a gait
    /// supplies a path from the default entrance to that mark. Preserve
    /// both ends of any neighbouring travel, contact or authored curve.
    private static func planted(_ source:[Staging],board:DirectorBoard,places:[String]) -> [Staging] {
        let holds:Set<String>=["静候","表情","点头","摇头","挥手","鞠躬","回望"]
        let insert=board.heldInsert
        func free(_ i:Int,_ actor:Int) -> Bool {
            let shot=board.shots[i]
            // A solo insert occupies a hand, not a travel path. Keep the
            // planted actor on the composition mark through the close-up.
            let inHand=insert != nil && shot.prop==insert && shot.carry==actor && shot.moves==["静候"]
            return holds.contains(shot.moves[actor]) && shot.actorView==nil && shot.duel==nil &&
                (shot.carry==nil || inHand) && shot.handoff==nil && shot.listenerReaction==nil &&
                !shot.moves.contains(where:DirectorBoard.contactMoves.contains) &&
                shot.originalPerformance?.contains(where:{ $0.actor==actor }) != true
        }
        var starts=source.map(\.start),ends=source.map(\.end)
        for actor in board.cast.indices {
            var i=0
            while i<source.count {
                guard free(i,actor) else { i+=1;continue }
                let first=i
                repeat { i+=1 } while i<source.count && places[i]==places[first] && free(i,actor)
                let entry=first>0 && places[first-1]==places[first] ? source[first].start[actor] : nil
                let exit=i<source.count && places[i]==places[first] ? source[i-1].end[actor] : nil
                if let entry,let exit,entry != exit { continue }
                let x=entry ?? exit ?? source[first].end[actor]
                for j in first..<i {
                    starts[j][actor]=x
                    ends[j][actor]=x
                }
            }
        }
        // Accept a formation as a unit. A stationary partner must never
        // narrow a passing lane or invalidate a deliberate contact spacing.
        for i in source.indices where starts[i] != source[i].start || ends[i] != source[i].end {
            guard allowed(starts[i]),allowed(ends[i]) else { return source }
        }
        return source.indices.map { i in
            Staging(start:starts[i],end:ends[i],recalled:source[i].recalled,
                    matchCamera:source[i].matchCamera,limited:source[i].limited)
        }
    }

    static func allowed(_ stage:[Int]) -> Bool {
        !stage.isEmpty && stage.allSatisfy { (12...88).contains($0) } &&
        zip(stage,stage.dropFirst()).allSatisfy { $1-$0 >= 18 }
    }
}
