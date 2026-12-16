import Foundation

/// A match on action shares one performance clock across an edit. A board
/// cannot enable it: the author must specify it in the actual next story beat.
enum FilmActionMatch {
    enum Gesture: String, CaseIterable {
        case wave = "挥手", nod = "点头", shake = "摇头", bow = "鞠躬"
    }
    struct Pair {
        let incoming: Int
        let actor: Int
        let gesture: Gesture
        let start: Int
        let last: Int

        func phase(_ frame:Int) -> Double {
            Double(frame-start)/Double(last-start)
        }
    }

    private static func requested(_ beat:String) -> Bool {
        let b = beat.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:#"^\d{1,2}\s*秒\s*[，,]\s*"#,with:"",options:.regularExpression)
        func cue(_ text:String) -> Bool {
            text == "动作接切" || text.hasPrefix("动作接切，") || text.hasPrefix("动作接切,") || text.hasPrefix("动作接切【")
        }
        if cue(b) { return true }
        if b.hasPrefix("【"), let close = b.firstIndex(of:"】") {
            return cue(b[b.index(after:close)...].trimmingCharacters(in:.whitespacesAndNewlines))
        }
        return false
    }

    static func hasRequest(_ brief:String) -> Bool {
        FilmAgentStory.storyBody(brief).map { FilmAgentStory.storyBeats($0).contains(where:requested) } ?? false
    }

    private struct Mark: Equatable {
        let actor: Int
        let gesture: Gesture
    }

    /// Do not assign a gesture from a pronoun, infer which of several
    /// named actors acts, or override an expressly moving performance.
    private static func marks(_ beat:String, names:[String]) -> [Mark] {
        var text = beat
        if let open = text.firstIndex(of:"【"), let close = text[open...].firstIndex(of:"】") {
            text.removeSubrange(open...close)
        }
        return text.components(separatedBy:CharacterSet(charactersIn:"，,、")).compactMap { phrase in
            guard !["没有","不再","不要","并未","不是","不挥手","不点头","不摇头","不鞠躬",
                     "走","跑","跳","跃","离开","抛","扔","退场","扑","闪避","前行"].contains(where:phrase.contains)
            else { return nil }
            let actions = Gesture.allCases.filter { phrase.contains($0.rawValue) }
            guard actions.count == 1, let gesture = actions.first,
                  let verb = phrase.range(of:gesture.rawValue) else { return nil }
            let local = Set(FilmAgentStory.cast(phrase))
            let named = names.indices.filter { phrase.contains(names[$0]) || local.contains(names[$0]) }
            guard named.count == 1, let actor = named.first, let subject = phrase.range(of:names[actor]),
                  subject.lowerBound < verb.lowerBound else { return nil }
            return Mark(actor:actor,gesture:gesture)
        }
    }

    static func pairs(_ board:DirectorBoard,brief:String,seconds:Int,staging:[FilmSceneContinuity.Staging]) throws -> [Pair] {
        guard hasRequest(brief), let body = FilmAgentStory.storyBody(brief) else { return [] }
        let beats = FilmAgentStory.storyBeats(body)
        let cuts = board.cuts(seconds)
        guard cuts.count == staging.count, beats.count <= cuts.count else {
            throw DirectionFailure("动作接切与原文镜头数不一致。")
        }
        var occupied = Set<Int>(), pairs = [Pair]()
        let names = board.cast.map(\.name)
        for (i,beat) in beats.enumerated() where requested(beat) {
            try Task.checkCancellation()
            guard i > 0, !occupied.contains(i-1), !occupied.contains(i) else {
                throw DirectionFailure("镜 \(i+1) 要接动作：请先用一个独立镜头开始动作，每次只接前一镜。")
            }
            let previous = marks(beats[i-1],names:names)
            let candidates = marks(beat,names:names).filter { mark in
                previous.filter { $0 == mark }.count == 1 &&
                board.shots[i-1].moves[mark.actor] == mark.gesture.rawValue &&
                board.shots[i].moves[mark.actor] == mark.gesture.rawValue
            }
            // A separate reaction in only one shot remains independent.
            // If two actors both match, don't assume which performance to time.
            guard candidates.count == 1, let mark = candidates.first else {
                throw DirectionFailure("镜 \(i+1) 要接动作：前后镜请写同一位演员和同一个挥手、点头、摇头或鞠躬。")
            }
            let first = staging[i-1], second = staging[i]
            guard first.start[mark.actor] == first.end[mark.actor],
                  second.start[mark.actor] == second.end[mark.actor],
                  first.end[mark.actor] == second.start[mark.actor], second.recalled == nil else {
                throw DirectionFailure("镜 \(i+1) 的动作接切要求演员原地表演，不能同时改变画面站位。")
            }
            occupied.formUnion([i-1,i])
            pairs.append(.init(incoming:i,actor:mark.actor,gesture:mark.gesture,
                               start:cuts[i-1].lowerBound,last:cuts[i].upperBound-1))
        }
        return pairs
    }
}

/// A stock actor crosses actual picture edits without restarting a walk.
/// Use one monotone path through the staged positions and one footfall clock.
enum FilmWalkMatch {
    struct Run {
        let actor:Int
        let shots:ClosedRange<Int>
        let times:[Int]
        let travel:[Double]
        let tangents:[Double]
        let firstX:Double
        let direction:Double

        var distance:Double { travel[travel.count-1] }

        func pose(_ frame:Int) -> (x:Double, leg:Double, acting:Double) {
            let first = times[0], last = times[times.count-1]
            let i = times.indices.dropLast().last(where:{ times[$0] <= frame }) ?? 0
            let span = Double(times[i+1]-times[i])
            let t = min(1,max(0,Double(frame-times[i])/span))
            let u = t*t*(3-2*t)
            let a = travel[i], b = travel[i+1]
            let position = a+(b-a)*u+span*t*(1-t)*((1-t)*tangents[i]-t*tangents[i+1])
            return (firstX+direction*position,min(1,max(0,position/distance)),
                    min(1,max(0,Double(frame-first)/Double(last-first))))
        }
    }

    static func flagged(_ beat:String) -> Bool {
        var text = beat.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:#"^\d{1,2}\s*秒\s*[，,]\s*"#,with:"",options:.regularExpression)
        if text.hasPrefix("【"), let end = text.firstIndex(of:"】") {
            text = text[text.index(after:end)...].trimmingCharacters(in:.whitespacesAndNewlines)
        }
        return text == "行走接切" || text.hasPrefix("行走接切，") || text.hasPrefix("行走接切,")
    }

    static func hasRequest(_ visual:String) -> Bool {
        FilmAgentStory.storyBody(visual).map { FilmAgentStory.storyBeats($0).contains(where:flagged) } ?? false
    }

    private static func heading(_ beat:String,actor:String) -> Int? {
        let phrases = beat.components(separatedBy:CharacterSet(charactersIn:"，,、"))
        let qualified = phrases.compactMap { phrase -> Int? in
            guard let name = phrase.range(of:actor), let walk = phrase.range(of:#"走|迈步|前行"#,options:.regularExpression),
                  name.upperBound <= walk.lowerBound,
                  !["停","不要","不再","并未","转身","回头","跑","奔","跳","挥手","鞠躬","演示"].contains(where:phrase.contains),
                  FilmAgentStory.cast(phrase) == [actor] else { return nil }
            return FilmAgentStory.walkingDirection(phrase)
        }
        return qualified.count == 1 ? qualified[0] : nil
    }

    static func runs(_ board:DirectorBoard,brief:String,seconds:Int,staging:[FilmSceneContinuity.Staging],
                     places:[String]) throws -> [Run] {
        guard hasRequest(brief), let body = FilmAgentStory.storyBody(brief) else { return [] }
        let cuts = board.cuts(seconds), beats = FilmAgentStory.storyBeats(body)
        guard beats.count <= cuts.count, staging.count == cuts.count, places.count == cuts.count else {
            throw DirectionFailure("行走接切需要原文和分镜逐镜对应。")
        }
        var groups = [(range:ClosedRange<Int>,actor:Int,heading:Int)]()
        for (i,beat) in beats.enumerated() where flagged(beat) {
            try Task.checkCancellation()
            let example = DirectionFailure("镜 \(i+1) 的行走接切需要同一场地、同一位侧身演员和同方向的步行。请在两镜写明角色和方向，不混入跑跳、转身或挥手。")
            guard i > 0, places[i-1] == places[i], staging[i].recalled == nil else { throw example }
            let choices = board.cast.indices.filter { actor in
                let name = board.cast[actor].name
                guard board.shots[i-1].moves[actor] == "前行", board.shots[i].moves[actor] == "前行",
                      let a = heading(beats[i-1],actor:name), let b = heading(beat,actor:name), a == b else { return false }
                let from = staging[i-1], to = staging[i]
                return (from.end[actor]-from.start[actor])*a >= 4 && (to.end[actor]-to.start[actor])*a >= 4 &&
                    from.end[actor] == to.start[actor]
            }
            guard let actor = choices.first, choices.count == 1,
                  let d = heading(beat,actor:board.cast[actor].name) else { throw example }
            if let previous = groups.last, previous.range.upperBound == i-1 {
                guard previous.actor == actor, previous.heading == d, i-previous.range.lowerBound < 4 else {
                    throw DirectionFailure("一次行走接切最多串联 4 个镜头，不能中途换人或改方向。")
                }
                groups[groups.count-1].range = previous.range.lowerBound...i
            } else {
                groups.append((i-1...i,actor,d))
            }
        }
        return groups.map { group in
            let r = group.range, actor = group.actor
            let first = staging[r.lowerBound].start[actor]
            let frames = r.map { cuts[$0].lowerBound } + [cuts[r.upperBound].upperBound-1]
            let distance = [0.0] + r.map { Double(abs(staging[$0].end[actor]-first))*19.2 }
            let width = zip(frames,frames.dropFirst()).map { Double($1-$0) }
            let secants = distance.indices.dropLast().map { (distance[$0+1]-distance[$0])/width[$0] }
            var derivative = [0.0]
            for j in 1..<(frames.count-1) {
                // PCHIP weighted harmonic mean. Monotone on every interval
                // without silently moving an authored position at a cut.
                let w0 = 2*width[j]+width[j-1], w1 = width[j]+2*width[j-1]
                derivative.append((w0+w1)/(w0/secants[j-1]+w1/secants[j]))
            }
            derivative.append(0)
            return Run(actor:actor,shots:r,times:frames,travel:distance,tangents:derivative,firstX:Double(first)*19.2,
                       direction:Double(group.heading))
        }
    }
}
